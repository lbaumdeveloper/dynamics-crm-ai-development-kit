using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Text;
using ModelContextProtocol.Client;
using ModelContextProtocol.Protocol;

namespace CrmDevMcp.Tests;

public sealed class StdioServerTests : IAsyncLifetime
{
    private readonly HttpListener listener = new();
    private readonly ConcurrentQueue<string> requests = new();
    private string baseUrl = string.Empty;
    private Task? serving;

    public Task InitializeAsync()
    {
        var port = FreePort();
        baseUrl = $"http://127.0.0.1:{port}/DevOrg";
        listener.Prefixes.Add($"http://127.0.0.1:{port}/");
        listener.Start();
        serving = Task.Run(ServeAsync);
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        listener.Stop();
        listener.Close();
        if (serving is not null)
        {
            await serving;
        }
    }

    [Fact]
    public async Task Server_lists_tools_and_answers_over_stdio_with_get_only()
    {
        var serverDll = typeof(CrmDevTools).Assembly.Location;
        var transport = new StdioClientTransport(new StdioClientTransportOptions
        {
            Name = "crm-dev",
            Command = "dotnet",
            Arguments = [serverDll],
            EnvironmentVariables = new Dictionary<string, string?> { ["CRM_DEV_URL"] = baseUrl, ["CRM_DEV_MAX_ROWS"] = "7" }
        });

        await using var client = await McpClient.CreateAsync(transport);

        var tools = await client.ListToolsAsync();
        Assert.Equal(
            ["get_async_operations", "get_entity_metadata", "get_option_set", "get_plugin_trace_logs", "list_plugin_steps", "query_records"],
            tools.Select(t => t.Name).Order(StringComparer.Ordinal));

        var result = await client.CallToolAsync("list_plugin_steps", new Dictionary<string, object?> { ["entity"] = "account" });
        var text = Assert.IsType<TextContentBlock>(result.Content.Single()).Text;

        Assert.NotEqual(true, result.IsError);
        Assert.Contains("\"images\":[{\"name\":\"PreImage\"", text, StringComparison.Ordinal);
        Assert.Contains("40 (Post-operation)", text, StringComparison.Ordinal);
        Assert.All(requests, r => Assert.StartsWith("GET /DevOrg/api/data/v9.0/", r, StringComparison.Ordinal));
        Assert.Contains(requests, r => r.Contains("count%3D%227%22", StringComparison.OrdinalIgnoreCase) || r.Contains("count=\"7\"", StringComparison.Ordinal));
    }

    private async Task ServeAsync()
    {
        while (listener.IsListening)
        {
            HttpListenerContext context;
            try
            {
                context = await listener.GetContextAsync();
            }
            catch (Exception e) when (e is HttpListenerException or ObjectDisposedException)
            {
                return;
            }

            var raw = context.Request.RawUrl ?? string.Empty;
            requests.Enqueue($"{context.Request.HttpMethod} {raw}");
            var body = raw.Contains("/sdkmessageprocessingstepimages", StringComparison.Ordinal)
                ? """{"value":[{"_sdkmessageprocessingstepid_value":"6f1c8d4e-0000-0000-0000-000000000001","_sdkmessageprocessingstepid_value@OData.Community.Display.V1.FormattedValue":"Step","name":"PreImage","entityalias":"pre","attributes":"name"}]}"""
                : """{"value":[{"sdkmessageprocessingstepid":"6f1c8d4e-0000-0000-0000-000000000001","name":"Step","stage":40,"stage@OData.Community.Display.V1.FormattedValue":"Post-operation"}]}""";

            var bytes = Encoding.UTF8.GetBytes(body);
            context.Response.ContentType = "application/json";
            await context.Response.OutputStream.WriteAsync(bytes);
            context.Response.Close();
        }
    }

    private static int FreePort()
    {
        using var socket = new TcpListener(IPAddress.Loopback, 0);
        socket.Start();
        return ((IPEndPoint)socket.LocalEndpoint).Port;
    }
}
