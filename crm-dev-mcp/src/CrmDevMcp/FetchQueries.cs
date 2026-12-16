using System.Globalization;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace CrmDevMcp;

/// <summary>Builds the FetchXML queries used by the tools. Values are added as XML attributes, never concatenated.</summary>
internal static partial class FetchQueries
{
    public static readonly IReadOnlyDictionary<string, int> AsyncStatusCodes = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase)
    {
        ["waitingForResources"] = 0,
        ["waiting"] = 10,
        ["inProgress"] = 20,
        ["succeeded"] = 30,
        ["failed"] = 31,
        ["canceled"] = 32
    };

    [GeneratedRegex("^[a-z][a-z0-9_]{0,99}$")]
    private static partial Regex LogicalNamePattern();

    /// <summary>Throws if the value is not a plausible CE logical name, so it can be placed into a URL segment safely.</summary>
    public static string RequireLogicalName(string value, string parameterName)
    {
        var normalized = value.Trim().ToLowerInvariant();
        if (!LogicalNamePattern().IsMatch(normalized))
        {
            throw new ArgumentException($"'{value}' is not a valid logical name.", parameterName);
        }

        return normalized;
    }

    public static string PluginSteps(string? entity, string? message, string? pluginTypeContains, bool includeDisabled, bool includeSystemSteps, int top)
    {
        var filter = new XElement("filter");
        if (!includeDisabled)
        {
            filter.Add(Condition("statecode", "eq", "0"));
        }

        if (!includeSystemSteps)
        {
            filter.Add(Condition("customizationlevel", "eq", "1"));
        }

        var messageLink = Link("sdkmessage", "sdkmessageid", "sdkmessageid", "message", "inner", Attributes("name"));
        if (!string.IsNullOrWhiteSpace(message))
        {
            messageLink.Add(new XElement("filter", Condition("name", "eq", message.Trim())));
        }

        var filterLink = Link("sdkmessagefilter", "sdkmessagefilterid", "sdkmessagefilterid", "filter", string.IsNullOrWhiteSpace(entity) ? "outer" : "inner", Attributes("primaryobjecttypecode", "secondaryobjecttypecode"));
        if (!string.IsNullOrWhiteSpace(entity))
        {
            filterLink.Add(new XElement("filter", Condition("primaryobjecttypecode", "eq", RequireLogicalName(entity, nameof(entity)))));
        }

        var typeLink = Link("plugintype", "plugintypeid", "plugintypeid", "plugin", string.IsNullOrWhiteSpace(pluginTypeContains) ? "outer" : "inner", Attributes("typename", "assemblyname"));
        if (!string.IsNullOrWhiteSpace(pluginTypeContains))
        {
            typeLink.Add(new XElement("filter", Condition("typename", "like", Contains(pluginTypeContains))));
        }

        return Fetch("sdkmessageprocessingstep", top,
            Attributes("sdkmessageprocessingstepid", "name", "stage", "mode", "rank", "filteringattributes", "statecode", "asyncautodelete", "supporteddeployment", "configuration"),
            Order("name"),
            filter.HasElements ? filter : null,
            messageLink, filterLink, typeLink);
    }

    public static string StepImages(IEnumerable<Guid> stepIds)
    {
        var condition = new XElement("condition", new XAttribute("attribute", "sdkmessageprocessingstepid"), new XAttribute("operator", "in"));
        foreach (var id in stepIds)
        {
            condition.Add(new XElement("value", id.ToString("D")));
        }

        return Fetch("sdkmessageprocessingstepimage", null,
            Attributes("sdkmessageprocessingstepid", "name", "entityalias", "imagetype", "attributes", "messagepropertyname"),
            new XElement("filter", condition));
    }

    public static string PluginTraceLogs(string? typeNameContains, string? message, string? entity, Guid? correlationId, DateTime sinceUtc, bool onlyExceptions, int top)
    {
        var filter = new XElement("filter", Condition("createdon", "ge", sinceUtc.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture)));
        if (!string.IsNullOrWhiteSpace(typeNameContains))
        {
            filter.Add(Condition("typename", "like", Contains(typeNameContains)));
        }

        if (!string.IsNullOrWhiteSpace(message))
        {
            filter.Add(Condition("messagename", "eq", message.Trim()));
        }

        if (!string.IsNullOrWhiteSpace(entity))
        {
            filter.Add(Condition("primaryentity", "eq", RequireLogicalName(entity, nameof(entity))));
        }

        if (correlationId is { } id)
        {
            filter.Add(Condition("correlationid", "eq", id.ToString("D")));
        }

        if (onlyExceptions)
        {
            filter.Add(new XElement("condition", new XAttribute("attribute", "exceptiondetails"), new XAttribute("operator", "not-null")));
        }

        return Fetch("plugintracelog", top,
            Attributes("plugintracelogid", "createdon", "typename", "messagename", "primaryentity", "mode", "operationtype", "depth", "correlationid", "requestid", "performanceexecutionduration", "exceptiondetails", "messageblock"),
            Order("createdon", descending: true),
            filter);
    }

    public static string AsyncOperations(string status, string? nameContains, DateTime sinceUtc, int top)
    {
        var filter = new XElement("filter", Condition("createdon", "ge", sinceUtc.ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture)));
        if (!string.Equals(status, "all", StringComparison.OrdinalIgnoreCase))
        {
            if (!AsyncStatusCodes.TryGetValue(status, out var code))
            {
                throw new ArgumentException($"Unknown status '{status}'. Use one of: all, {string.Join(", ", AsyncStatusCodes.Keys)}.", nameof(status));
            }

            filter.Add(Condition("statuscode", "eq", code.ToString(CultureInfo.InvariantCulture)));
        }

        if (!string.IsNullOrWhiteSpace(nameContains))
        {
            filter.Add(Condition("name", "like", Contains(nameContains)));
        }

        return Fetch("asyncoperation", top,
            Attributes("asyncoperationid", "name", "operationtype", "statuscode", "createdon", "startedon", "completedon", "regardingobjectid", "correlationid", "errorcode", "retrycount", "message", "friendlymessage"),
            Order("createdon", descending: true),
            filter);
    }

    /// <summary>Parses user-supplied FetchXML, rejects DTDs, and caps the row count. Returns the root entity name and the rewritten query.</summary>
    public static (string Entity, string FetchXml) LimitUserFetch(string fetchXml, int maxRows)
    {
        var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
        XDocument document;
        using (var reader = XmlReader.Create(new StringReader(fetchXml), settings))
        {
            document = XDocument.Load(reader);
        }

        var fetch = document.Root is { Name.LocalName: "fetch" } root ? root : throw new ArgumentException("FetchXML must have a <fetch> root element.", nameof(fetchXml));
        var entity = fetch.Element("entity")?.Attribute("name")?.Value ?? throw new ArgumentException("FetchXML needs an <entity name=\"...\"> element.", nameof(fetchXml));

        fetch.Attribute("top")?.Remove();
        var isAggregate = string.Equals(fetch.Attribute("aggregate")?.Value, "true", StringComparison.OrdinalIgnoreCase);
        if (!isAggregate)
        {
            var requested = int.TryParse(fetch.Attribute("count")?.Value, out var count) && count > 0 ? count : maxRows;
            fetch.SetAttributeValue("count", Math.Min(requested, maxRows));
            fetch.Attribute("page")?.Remove();
        }

        return (RequireLogicalName(entity, nameof(fetchXml)), fetch.ToString(SaveOptions.DisableFormatting));
    }

    private static string Fetch(string entity, int? top, params object?[] content)
    {
        var fetch = new XElement("fetch", new XAttribute("no-lock", "true"));
        if (top is { } count)
        {
            fetch.Add(new XAttribute("count", count));
        }

        fetch.Add(new XElement("entity", new XAttribute("name", entity), content));
        return fetch.ToString(SaveOptions.DisableFormatting);
    }

    private static XElement Link(string name, string from, string to, string alias, string linkType, IEnumerable<XElement> attributes) =>
        new("link-entity",
            new XAttribute("name", name),
            new XAttribute("from", from),
            new XAttribute("to", to),
            new XAttribute("alias", alias),
            new XAttribute("link-type", linkType),
            attributes);

    private static IEnumerable<XElement> Attributes(params string[] names) =>
        names.Select(n => new XElement("attribute", new XAttribute("name", n)));

    private static XElement Condition(string attribute, string op, string value) =>
        new("condition", new XAttribute("attribute", attribute), new XAttribute("operator", op), new XAttribute("value", value));

    private static XElement Order(string attribute, bool descending = false) =>
        new("order", new XAttribute("attribute", attribute), new XAttribute("descending", descending ? "true" : "false"));

    private static string Contains(string value) =>
        "%" + value.Trim().Replace("[", "[[]", StringComparison.Ordinal).Replace("%", "[%]", StringComparison.Ordinal).Replace("_", "[_]", StringComparison.Ordinal) + "%";
}
