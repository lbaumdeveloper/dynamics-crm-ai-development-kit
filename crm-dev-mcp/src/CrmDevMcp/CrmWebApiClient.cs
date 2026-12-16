using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace CrmDevMcp;

/// <summary>Read-only client for the CE v9 Web API. Only issues GET requests.</summary>
internal sealed class CrmWebApiClient(HttpClient http)
{
    private const string FormattedValueSuffix = "@OData.Community.Display.V1.FormattedValue";

    /// <summary>Creates an HttpClient that authenticates with NTLM/Negotiate using the given credential, or the process identity when null.</summary>
    public static HttpClient CreateHttpClient(CrmDevOptions options, ICredentials? credential)
    {
        var handler = new SocketsHttpHandler
        {
            Credentials = credential ?? CredentialCache.DefaultNetworkCredentials,
            PreAuthenticate = true,
            UseProxy = options.UseProxy,
            AutomaticDecompression = DecompressionMethods.All
        };

        var client = new HttpClient(handler) { BaseAddress = options.WebApiBaseUrl, Timeout = options.Timeout };
        client.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        client.DefaultRequestHeaders.Add("OData-MaxVersion", "4.0");
        client.DefaultRequestHeaders.Add("OData-Version", "4.0");
        client.DefaultRequestHeaders.Add("Prefer", "odata.include-annotations=\"OData.Community.Display.V1.FormattedValue\"");
        return client;
    }

    /// <summary>GETs a path relative to the Web API base URL and returns the parsed JSON body.</summary>
    public async Task<JsonNode> GetAsync(string relativeUrl, CancellationToken cancellationToken)
    {
        using var response = await http.GetAsync(new Uri(relativeUrl, UriKind.Relative), cancellationToken).ConfigureAwait(false);
        var body = await response.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode)
        {
            throw new CrmWebApiException(response.StatusCode, ExtractError(body));
        }

        return JsonNode.Parse(body) ?? new JsonObject();
    }

    /// <summary>Runs a FetchXML query against an entity set and returns the records with formatted values merged in.</summary>
    public async Task<JsonArray> FetchAsync(string entitySetName, string fetchXml, CancellationToken cancellationToken)
    {
        var result = await GetAsync($"{entitySetName}?fetchXml={Uri.EscapeDataString(fetchXml)}", cancellationToken).ConfigureAwait(false);
        return SimplifyRecords(result["value"]?.AsArray() ?? []);
    }

    /// <summary>Drops OData annotations and replaces option set, lookup and date values with "raw (formatted)" pairs.</summary>
    internal static JsonArray SimplifyRecords(JsonArray records)
    {
        var simplified = new JsonArray();
        foreach (var record in records.OfType<JsonObject>())
        {
            var item = new JsonObject();
            foreach (var (key, value) in record)
            {
                if (key.Contains('@', StringComparison.Ordinal))
                {
                    continue;
                }

                var formatted = record[key + FormattedValueSuffix]?.GetValue<string>();
                var raw = value?.DeepClone();
                item[key] = formatted is null || formatted == raw?.ToString()
                    ? raw
                    : JsonValue.Create($"{raw} ({formatted})");
            }

            simplified.Add(item);
        }

        return simplified;
    }

    private static string ExtractError(string body)
    {
        try
        {
            return JsonNode.Parse(body)?["error"]?["message"]?.GetValue<string>() ?? body;
        }
        catch (JsonException)
        {
            return body.Length > 500 ? body[..500] : body;
        }
    }
}

/// <summary>Raised when the Web API returns a non-success status code.</summary>
internal sealed class CrmWebApiException(HttpStatusCode statusCode, string message)
    : Exception($"CE Web API returned {(int)statusCode} {statusCode}: {message}")
{
    public HttpStatusCode StatusCode { get; } = statusCode;
}
