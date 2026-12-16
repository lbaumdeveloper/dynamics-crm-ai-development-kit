using System.Collections.Concurrent;
using System.ComponentModel;
using System.Text.Json;
using System.Text.Json.Nodes;
using ModelContextProtocol.Server;

namespace CrmDevMcp;

/// <summary>Read-only MCP tools for inspecting the shared CE dev organization.</summary>
[McpServerToolType]
internal sealed class CrmDevTools(CrmWebApiClient client, CrmDevOptions options)
{
    private const int MaxTextLength = 4000;
    private static readonly JsonSerializerOptions OutputJson = new() { WriteIndented = false };
    private static readonly ConcurrentDictionary<string, string> EntitySetNames = new(StringComparer.OrdinalIgnoreCase);

    [McpServerTool(Name = "list_plugin_steps", ReadOnly = true, Idempotent = true)]
    [Description("Lists registered plugin steps (sdkmessageprocessingstep) with stage, mode, rank, filtering attributes and their pre/post images. By default only enabled custom steps.")]
    public async Task<string> ListPluginStepsAsync(
        [Description("Entity logical name, e.g. account")] string? entity = null,
        [Description("SDK message name, e.g. Create, Update, Delete")] string? message = null,
        [Description("Part of the plugin type name, e.g. AccountPostUpdate")] string? pluginTypeContains = null,
        [Description("Include disabled steps")] bool includeDisabled = false,
        [Description("Include Microsoft system steps")] bool includeSystemSteps = false,
        CancellationToken cancellationToken = default)
    {
        var steps = await client.FetchAsync("sdkmessageprocessingsteps",
            FetchQueries.PluginSteps(entity, message, pluginTypeContains, includeDisabled, includeSystemSteps, options.MaxRows),
            cancellationToken).ConfigureAwait(false);

        var stepIds = steps
            .Select(s => s?["sdkmessageprocessingstepid"]?.ToString())
            .Select(id => Guid.TryParse(id, out var guid) ? guid : Guid.Empty)
            .Where(id => id != Guid.Empty)
            .ToList();

        if (stepIds.Count > 0)
        {
            var images = await client.FetchAsync("sdkmessageprocessingstepimages", FetchQueries.StepImages(stepIds), cancellationToken).ConfigureAwait(false);
            AttachImages(steps, images);
        }

        return Serialize(steps);
    }

    [McpServerTool(Name = "get_plugin_trace_logs", ReadOnly = true, Idempotent = true)]
    [Description("Reads plug-in trace log entries (plugintracelog), newest first. Requires plug-in trace logging to be enabled in System Settings > Customization.")]
    public async Task<string> GetPluginTraceLogsAsync(
        [Description("Part of the plugin type name")] string? typeNameContains = null,
        [Description("SDK message name, e.g. Update")] string? message = null,
        [Description("Primary entity logical name")] string? entity = null,
        [Description("Correlation id to follow one request across plugins")] string? correlationId = null,
        [Description("Look back this many minutes (default 60)")] int sinceMinutes = 60,
        [Description("Only entries with exception details")] bool onlyExceptions = false,
        [Description("Maximum entries (capped by server setting)")] int top = 20,
        CancellationToken cancellationToken = default)
    {
        var correlation = string.IsNullOrWhiteSpace(correlationId) ? (Guid?)null : Guid.Parse(correlationId);
        var logs = await client.FetchAsync("plugintracelogs",
            FetchQueries.PluginTraceLogs(typeNameContains, message, entity, correlation, Since(sinceMinutes), onlyExceptions, Cap(top)),
            cancellationToken).ConfigureAwait(false);

        TruncateText(logs, "messageblock", "exceptiondetails");
        return Serialize(logs);
    }

    [McpServerTool(Name = "get_async_operations", ReadOnly = true, Idempotent = true)]
    [Description("Reads system jobs (asyncoperation) such as async plugins and workflows, newest first, with error messages.")]
    public async Task<string> GetAsyncOperationsAsync(
        [Description("all, waitingForResources, waiting, inProgress, succeeded, failed, canceled (default failed)")] string status = "failed",
        [Description("Part of the job name")] string? nameContains = null,
        [Description("Look back this many minutes (default 1440)")] int sinceMinutes = 1440,
        [Description("Maximum entries (capped by server setting)")] int top = 20,
        CancellationToken cancellationToken = default)
    {
        var jobs = await client.FetchAsync("asyncoperations",
            FetchQueries.AsyncOperations(status, nameContains, Since(sinceMinutes), Cap(top)),
            cancellationToken).ConfigureAwait(false);

        TruncateText(jobs, "message", "friendlymessage");
        return Serialize(jobs);
    }

    [McpServerTool(Name = "get_entity_metadata", ReadOnly = true, Idempotent = true)]
    [Description("Returns entity metadata: entity set name, primary attributes and all attributes with type, required level, max length and lookup targets.")]
    public async Task<string> GetEntityMetadataAsync(
        [Description("Entity logical name, e.g. account")] string entity,
        [Description("Only attributes whose logical name contains this text")] string? attributeContains = null,
        CancellationToken cancellationToken = default)
    {
        var name = FetchQueries.RequireLogicalName(entity, nameof(entity));
        var path = $"EntityDefinitions(LogicalName='{name}')";

        var definition = await client.GetAsync(
            $"{path}?$select=LogicalName,SchemaName,EntitySetName,PrimaryIdAttribute,PrimaryNameAttribute,ObjectTypeCode,IsCustomEntity,OwnershipType,DisplayName" +
            "&$expand=Attributes($select=LogicalName,SchemaName,AttributeType,RequiredLevel,IsCustomAttribute,IsValidForCreate,IsValidForUpdate,DisplayName)",
            cancellationToken).ConfigureAwait(false);
        var lookups = await client.GetAsync($"{path}/Attributes/Microsoft.Dynamics.CRM.LookupAttributeMetadata?$select=LogicalName,Targets", cancellationToken).ConfigureAwait(false);
        var strings = await client.GetAsync($"{path}/Attributes/Microsoft.Dynamics.CRM.StringAttributeMetadata?$select=LogicalName,MaxLength", cancellationToken).ConfigureAwait(false);

        return Serialize(MetadataShaper.Entity(definition, lookups, strings, attributeContains));
    }

    [McpServerTool(Name = "get_option_set", ReadOnly = true, Idempotent = true)]
    [Description("Returns the options (value and label) of a choice, multi-select choice, status, state or two-option attribute.")]
    public async Task<string> GetOptionSetAsync(
        [Description("Entity logical name")] string entity,
        [Description("Attribute logical name")] string attribute,
        CancellationToken cancellationToken = default)
    {
        var path = $"EntityDefinitions(LogicalName='{FetchQueries.RequireLogicalName(entity, nameof(entity))}')/Attributes(LogicalName='{FetchQueries.RequireLogicalName(attribute, nameof(attribute))}')";
        var attributeInfo = await client.GetAsync($"{path}?$select=LogicalName,AttributeType,AttributeTypeName", cancellationToken).ConfigureAwait(false);
        var metadataType = MetadataShaper.OptionSetMetadataType(attributeInfo);
        var expand = metadataType == "BooleanAttributeMetadata" ? "OptionSet" : "OptionSet,GlobalOptionSet";
        var optionSet = await client.GetAsync($"{path}/Microsoft.Dynamics.CRM.{metadataType}?$select=LogicalName&$expand={expand}", cancellationToken).ConfigureAwait(false);

        return Serialize(MetadataShaper.Options(optionSet));
    }

    [McpServerTool(Name = "query_records", ReadOnly = true, Idempotent = true)]
    [Description("Runs a read-only FetchXML query against the dev org. Row count is capped by the server. Use it to verify data after a deploy, not for bulk export.")]
    public async Task<string> QueryRecordsAsync(
        [Description("FetchXML query with a <fetch> root")] string fetchXml,
        CancellationToken cancellationToken = default)
    {
        var (entity, limited) = FetchQueries.LimitUserFetch(fetchXml, options.MaxRows);
        var entitySet = await GetEntitySetNameAsync(entity, cancellationToken).ConfigureAwait(false);
        var records = await client.FetchAsync(entitySet, limited, cancellationToken).ConfigureAwait(false);
        return Serialize(records);
    }

    internal static void AttachImages(JsonArray steps, JsonArray images)
    {
        var byStep = images
            .OfType<JsonObject>()
            .GroupBy(i => i["_sdkmessageprocessingstepid_value"]?.ToString()?.Split(' ')[0] ?? string.Empty, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.ToList(), StringComparer.OrdinalIgnoreCase);

        foreach (var step in steps.OfType<JsonObject>())
        {
            var id = step["sdkmessageprocessingstepid"]?.ToString() ?? string.Empty;
            var stepImages = new JsonArray();
            foreach (var image in byStep.GetValueOrDefault(id) ?? [])
            {
                var copy = (JsonObject)image.DeepClone();
                copy.Remove("_sdkmessageprocessingstepid_value");
                copy.Remove("sdkmessageprocessingstepimageid");
                stepImages.Add(copy);
            }

            step["images"] = stepImages;
        }
    }

    internal static void TruncateText(JsonArray records, params string[] fields)
    {
        foreach (var record in records.OfType<JsonObject>())
        {
            foreach (var field in fields)
            {
                if (record[field]?.GetValueKind() == JsonValueKind.String && record[field]!.GetValue<string>() is { Length: > MaxTextLength } text)
                {
                    record[field] = text[..MaxTextLength] + $"... [truncated, {text.Length} chars]";
                }
            }
        }
    }

    private async Task<string> GetEntitySetNameAsync(string entity, CancellationToken cancellationToken)
    {
        if (EntitySetNames.TryGetValue(entity, out var cached))
        {
            return cached;
        }

        var definition = await client.GetAsync($"EntityDefinitions(LogicalName='{entity}')?$select=EntitySetName", cancellationToken).ConfigureAwait(false);
        var entitySet = definition["EntitySetName"]?.GetValue<string>() ?? throw new InvalidOperationException($"No entity set name for '{entity}'.");
        EntitySetNames[entity] = entitySet;
        return entitySet;
    }

    private int Cap(int top) => Math.Clamp(top, 1, options.MaxRows);

    private static DateTime Since(int minutes) => DateTime.UtcNow.AddMinutes(-Math.Clamp(minutes, 1, 60 * 24 * 30));

    private static string Serialize(JsonNode node) => node.ToJsonString(OutputJson);
}
