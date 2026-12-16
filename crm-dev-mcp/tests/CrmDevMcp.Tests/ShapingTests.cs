using System.Text.Json.Nodes;
using CrmDevMcp;

namespace CrmDevMcp.Tests;

public class ShapingTests
{
    [Fact]
    public void SimplifyRecords_merges_formatted_values_and_drops_annotations()
    {
        var records = JsonNode.Parse("""
            [{
              "@odata.etag": "W/\"1\"",
              "stage": 40,
              "stage@OData.Community.Display.V1.FormattedValue": "Post-operation",
              "name": "Step",
              "name@OData.Community.Display.V1.FormattedValue": "Step",
              "rank": 1
            }]
            """)!.AsArray();

        var result = CrmWebApiClient.SimplifyRecords(records).Single()!.AsObject();

        Assert.Equal("40 (Post-operation)", result["stage"]!.GetValue<string>());
        Assert.Equal("Step", result["name"]!.GetValue<string>());
        Assert.Equal(1, result["rank"]!.GetValue<int>());
        Assert.False(result.ContainsKey("@odata.etag"));
    }

    [Fact]
    public void AttachImages_groups_images_by_step()
    {
        var stepId = Guid.NewGuid().ToString("D");
        var steps = JsonNode.Parse($$"""[{ "sdkmessageprocessingstepid": "{{stepId}}" }, { "sdkmessageprocessingstepid": "{{Guid.NewGuid()}}" }]""")!.AsArray();
        var images = JsonNode.Parse($$"""[{ "_sdkmessageprocessingstepid_value": "{{stepId}} (My step)", "entityalias": "pre", "attributes": "name" }]""")!.AsArray();

        CrmDevTools.AttachImages(steps, images);

        var attached = steps[0]!["images"]!.AsArray().Single()!.AsObject();
        Assert.Equal("pre", attached["entityalias"]!.GetValue<string>());
        Assert.False(attached.ContainsKey("_sdkmessageprocessingstepid_value"));
        Assert.Empty(steps[1]!["images"]!.AsArray());
    }

    [Fact]
    public void TruncateText_shortens_long_fields_only()
    {
        var records = new JsonArray(new JsonObject { ["messageblock"] = new string('x', 5000), ["typename"] = new string('y', 5000) });

        CrmDevTools.TruncateText(records, "messageblock");

        Assert.StartsWith(new string('x', 4000) + "... [truncated, 5000 chars]", records[0]!["messageblock"]!.GetValue<string>(), StringComparison.Ordinal);
        Assert.Equal(5000, records[0]!["typename"]!.GetValue<string>().Length);
    }

    [Fact]
    public void Entity_metadata_is_compacted_with_targets_and_max_length()
    {
        var definition = JsonNode.Parse("""
            {
              "LogicalName": "contact", "EntitySetName": "contacts", "PrimaryIdAttribute": "contactid",
              "DisplayName": { "UserLocalizedLabel": { "Label": "Contact" } },
              "Attributes": [
                { "LogicalName": "parentcustomerid", "AttributeType": "Customer", "RequiredLevel": { "Value": "None" } },
                { "LogicalName": "firstname", "AttributeType": "String", "RequiredLevel": { "Value": "Recommended" },
                  "DisplayName": { "LocalizedLabels": [ { "Label": "First Name" } ] } }
              ]
            }
            """)!;
        var lookups = JsonNode.Parse("""{ "value": [ { "LogicalName": "parentcustomerid", "Targets": ["account", "contact"] } ] }""")!;
        var strings = JsonNode.Parse("""{ "value": [ { "LogicalName": "firstname", "MaxLength": 50 } ] }""")!;

        var result = MetadataShaper.Entity(definition, lookups, strings, null);
        var attributes = result["attributes"]!.AsArray();

        Assert.Equal("Contact", result["displayName"]!.GetValue<string>());
        Assert.Equal("firstname", attributes[0]!["logicalName"]!.GetValue<string>());
        Assert.Equal("First Name", attributes[0]!["displayName"]!.GetValue<string>());
        Assert.Equal(50, attributes[0]!["maxLength"]!.GetValue<int>());
        Assert.Equal("Recommended", attributes[0]!["requiredLevel"]!.GetValue<string>());
        Assert.Equal(2, attributes[1]!["targets"]!.AsArray().Count);

        var filtered = MetadataShaper.Entity(definition, lookups, strings, "first");
        Assert.Single(filtered["attributes"]!.AsArray());
    }

    [Theory]
    [InlineData("Picklist", null, "PicklistAttributeMetadata")]
    [InlineData("Status", null, "StatusAttributeMetadata")]
    [InlineData("Boolean", null, "BooleanAttributeMetadata")]
    [InlineData("Virtual", "MultiSelectPicklistType", "MultiSelectPicklistAttributeMetadata")]
    public void OptionSetMetadataType_maps_attribute_types(string type, string? typeName, string expected)
    {
        var attribute = new JsonObject { ["AttributeType"] = type, ["AttributeTypeName"] = typeName is null ? null : new JsonObject { ["Value"] = typeName } };
        Assert.Equal(expected, MetadataShaper.OptionSetMetadataType(attribute));
    }

    [Fact]
    public void OptionSetMetadataType_rejects_non_choice_attributes() =>
        Assert.Throws<ArgumentException>(() => MetadataShaper.OptionSetMetadataType(new JsonObject { ["AttributeType"] = "String" }));

    [Fact]
    public void Options_reads_picklist_and_boolean_shapes()
    {
        var picklist = JsonNode.Parse("""
            { "LogicalName": "statuscode", "OptionSet": { "Name": "contact_statuscode", "IsGlobal": false,
              "Options": [ { "Value": 1, "State": 0, "Label": { "UserLocalizedLabel": { "Label": "Active" } } } ] } }
            """)!;
        var boolean = JsonNode.Parse("""
            { "LogicalName": "donotemail", "OptionSet": {
              "TrueOption": { "Value": 1, "Label": { "UserLocalizedLabel": { "Label": "Do Not Allow" } } },
              "FalseOption": { "Value": 0, "Label": { "UserLocalizedLabel": { "Label": "Allow" } } } } }
            """)!;

        var status = MetadataShaper.Options(picklist)["options"]!.AsArray().Single()!;
        Assert.Equal("Active", status["label"]!.GetValue<string>());
        Assert.Equal(0, status["state"]!.GetValue<int>());

        var flags = MetadataShaper.Options(boolean)["options"]!.AsArray();
        Assert.Equal(["Allow", "Do Not Allow"], flags.Select(o => o!["label"]!.GetValue<string>()));
    }

    [Fact]
    public void Options_falls_back_to_global_option_set()
    {
        var attribute = JsonNode.Parse("""
            { "LogicalName": "new_region", "GlobalOptionSet": { "Name": "new_region", "IsGlobal": true,
              "Options": [ { "Value": 100000000, "Label": { "UserLocalizedLabel": { "Label": "North" } } } ] } }
            """)!;

        var result = MetadataShaper.Options(attribute);
        Assert.True(result["isGlobal"]!.GetValue<bool>());
        Assert.Equal(100000000, result["options"]![0]!["value"]!.GetValue<int>());
    }
}
