using System.Text.Json.Nodes;

namespace CrmDevMcp;

/// <summary>Turns verbose Web API metadata responses into compact JSON for the agent.</summary>
internal static class MetadataShaper
{
    public static JsonObject Entity(JsonNode definition, JsonNode lookups, JsonNode strings, string? attributeContains)
    {
        var targets = (lookups["value"]?.AsArray() ?? [])
            .Where(a => a?["LogicalName"] is not null)
            .ToDictionary(a => a!["LogicalName"]!.GetValue<string>(), a => a!["Targets"]?.DeepClone());
        var maxLengths = (strings["value"]?.AsArray() ?? [])
            .Where(a => a?["LogicalName"] is not null)
            .ToDictionary(a => a!["LogicalName"]!.GetValue<string>(), a => a!["MaxLength"]?.DeepClone());

        var attributes = new JsonArray();
        foreach (var attribute in (definition["Attributes"]?.AsArray() ?? []).OfType<JsonObject>().OrderBy(a => a["LogicalName"]?.GetValue<string>(), StringComparer.Ordinal))
        {
            var logicalName = attribute["LogicalName"]?.GetValue<string>() ?? string.Empty;
            if (!string.IsNullOrEmpty(attributeContains) && !logicalName.Contains(attributeContains, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            var item = new JsonObject
            {
                ["logicalName"] = logicalName,
                ["schemaName"] = attribute["SchemaName"]?.DeepClone(),
                ["displayName"] = Label(attribute["DisplayName"]),
                ["type"] = attribute["AttributeType"]?.DeepClone(),
                ["requiredLevel"] = attribute["RequiredLevel"]?["Value"]?.DeepClone(),
                ["isCustom"] = attribute["IsCustomAttribute"]?.DeepClone(),
                ["validForCreate"] = attribute["IsValidForCreate"]?.DeepClone(),
                ["validForUpdate"] = attribute["IsValidForUpdate"]?.DeepClone()
            };

            if (targets.TryGetValue(logicalName, out var lookupTargets))
            {
                item["targets"] = lookupTargets;
            }

            if (maxLengths.TryGetValue(logicalName, out var maxLength))
            {
                item["maxLength"] = maxLength;
            }

            attributes.Add(item);
        }

        return new JsonObject
        {
            ["logicalName"] = definition["LogicalName"]?.DeepClone(),
            ["schemaName"] = definition["SchemaName"]?.DeepClone(),
            ["displayName"] = Label(definition["DisplayName"]),
            ["entitySetName"] = definition["EntitySetName"]?.DeepClone(),
            ["primaryIdAttribute"] = definition["PrimaryIdAttribute"]?.DeepClone(),
            ["primaryNameAttribute"] = definition["PrimaryNameAttribute"]?.DeepClone(),
            ["objectTypeCode"] = definition["ObjectTypeCode"]?.DeepClone(),
            ["isCustom"] = definition["IsCustomEntity"]?.DeepClone(),
            ["ownershipType"] = definition["OwnershipType"]?.DeepClone(),
            ["attributes"] = attributes
        };
    }

    /// <summary>Maps an attribute's type to the metadata type cast that exposes its OptionSet.</summary>
    public static string OptionSetMetadataType(JsonNode attribute)
    {
        var type = attribute["AttributeType"]?.GetValue<string>();
        var typeName = attribute["AttributeTypeName"]?["Value"]?.GetValue<string>();
        return (type, typeName) switch
        {
            ("Picklist", _) => "PicklistAttributeMetadata",
            ("State", _) => "StateAttributeMetadata",
            ("Status", _) => "StatusAttributeMetadata",
            ("Boolean", _) => "BooleanAttributeMetadata",
            (_, "MultiSelectPicklistType") => "MultiSelectPicklistAttributeMetadata",
            _ => throw new ArgumentException($"Attribute type '{type}' ({typeName}) has no option set.")
        };
    }

    public static JsonObject Options(JsonNode attribute)
    {
        var optionSet = attribute["OptionSet"] ?? attribute["GlobalOptionSet"];
        var options = new JsonArray();

        if (optionSet?["Options"] is JsonArray list)
        {
            foreach (var option in list.OfType<JsonObject>())
            {
                options.Add(Option(option));
            }
        }
        else
        {
            foreach (var key in new[] { "FalseOption", "TrueOption" })
            {
                if (optionSet?[key] is JsonObject option)
                {
                    options.Add(Option(option));
                }
            }
        }

        return new JsonObject
        {
            ["logicalName"] = attribute["LogicalName"]?.DeepClone(),
            ["optionSetName"] = optionSet?["Name"]?.DeepClone(),
            ["isGlobal"] = optionSet?["IsGlobal"]?.DeepClone(),
            ["options"] = options
        };
    }

    private static JsonObject Option(JsonObject option)
    {
        var item = new JsonObject
        {
            ["value"] = option["Value"]?.DeepClone(),
            ["label"] = Label(option["Label"])
        };

        if (option["State"] is { } state)
        {
            item["state"] = state.DeepClone();
        }

        return item;
    }

    private static string? Label(JsonNode? label) =>
        label?["UserLocalizedLabel"]?["Label"]?.GetValue<string>()
        ?? label?["LocalizedLabels"]?.AsArray().FirstOrDefault()?["Label"]?.GetValue<string>();
}
