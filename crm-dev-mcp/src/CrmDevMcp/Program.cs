using System.Net;
using CrmDevMcp;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

var options = CrmDevOptions.FromEnvironment(Environment.GetEnvironmentVariable);
NetworkCredential? credential = OperatingSystem.IsWindows() ? WindowsCredentialStore.Read(options.CredentialTarget) : null;

var builder = Host.CreateApplicationBuilder(args);
builder.Logging.ClearProviders();
builder.Logging.AddConsole(o => o.LogToStandardErrorThreshold = LogLevel.Trace);

builder.Services.AddSingleton(options);
builder.Services.AddSingleton(_ => new CrmWebApiClient(CrmWebApiClient.CreateHttpClient(options, credential)));
builder.Services
    .AddMcpServer(o => o.ServerInfo = new() { Name = "crm-dev", Version = typeof(CrmDevTools).Assembly.GetName().Version?.ToString() ?? "1.0.0" })
    .WithStdioServerTransport()
    .WithTools<CrmDevTools>();

if (credential is null)
{
    await Console.Error.WriteLineAsync($"crm-dev: no credential '{options.CredentialTarget}' in Credential Manager, using the process identity.").ConfigureAwait(false);
}

await builder.Build().RunAsync().ConfigureAwait(false);
