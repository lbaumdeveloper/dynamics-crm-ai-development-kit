using System.Xml;
using System.Xml.Linq;
using CrmDevMcp;

namespace CrmDevMcp.Tests;

public class FetchQueriesTests
{
    [Fact]
    public void PluginSteps_filters_entity_message_and_type_with_inner_joins()
    {
        var fetch = XElement.Parse(FetchQueries.PluginSteps("Account", "Update", "PostUpdate", includeDisabled: false, includeSystemSteps: false, top: 50));

        Assert.Equal("50", fetch.Attribute("count")?.Value);
        var links = fetch.Descendants("link-entity").ToDictionary(l => l.Attribute("alias")!.Value);
        Assert.Equal("inner", links["filter"].Attribute("link-type")!.Value);
        Assert.Equal("account", Condition(links["filter"], "primaryobjecttypecode"));
        Assert.Equal("Update", Condition(links["message"], "name"));
        Assert.Equal("%PostUpdate%", Condition(links["plugin"], "typename"));
        Assert.Equal("0", Condition(fetch.Element("entity")!, "statecode"));
        Assert.Equal("1", Condition(fetch.Element("entity")!, "customizationlevel"));
    }

    [Fact]
    public void PluginSteps_without_filters_uses_outer_joins_and_no_state_filter()
    {
        var fetch = XElement.Parse(FetchQueries.PluginSteps(null, null, null, includeDisabled: true, includeSystemSteps: true, top: 10));

        Assert.All(fetch.Descendants("link-entity").Where(l => l.Attribute("alias")!.Value != "message"), l => Assert.Equal("outer", l.Attribute("link-type")!.Value));
        Assert.Null(fetch.Element("entity")!.Element("filter"));
    }

    [Fact]
    public void Values_are_xml_escaped_and_like_wildcards_are_literal()
    {
        var xml = FetchQueries.PluginTraceLogs("a\"/><x>%_", null, null, null, DateTime.UtcNow, onlyExceptions: false, top: 5);
        var fetch = XElement.Parse(xml);

        Assert.Empty(fetch.Descendants("x"));
        Assert.Equal("%a\"/><x>[%][_]%", Condition(fetch, "typename"));
    }

    [Theory]
    [InlineData("account'")]
    [InlineData("1account")]
    [InlineData("acc ount")]
    [InlineData("")]
    public void RequireLogicalName_rejects_unsafe_names(string name) =>
        Assert.Throws<ArgumentException>(() => FetchQueries.RequireLogicalName(name, "entity"));

    [Fact]
    public void PluginTraceLogs_adds_exception_and_correlation_filters()
    {
        var correlation = Guid.NewGuid();
        var since = new DateTime(2026, 12, 16, 8, 30, 0, DateTimeKind.Utc);
        var fetch = XElement.Parse(FetchQueries.PluginTraceLogs(null, "Update", "contact", correlation, since, onlyExceptions: true, top: 5));

        Assert.Equal("2026-12-16T08:30:00Z", Condition(fetch, "createdon"));
        Assert.Equal(correlation.ToString("D"), Condition(fetch, "correlationid"));
        Assert.Equal("contact", Condition(fetch, "primaryentity"));
        Assert.Contains(fetch.Descendants("condition"), c => c.Attribute("attribute")!.Value == "exceptiondetails" && c.Attribute("operator")!.Value == "not-null");
        Assert.Equal("true", fetch.Descendants("order").Single().Attribute("descending")!.Value);
    }

    [Fact]
    public void AsyncOperations_maps_status_names_and_rejects_unknown()
    {
        var fetch = XElement.Parse(FetchQueries.AsyncOperations("failed", null, DateTime.UtcNow, 5));
        Assert.Equal("31", Condition(fetch, "statuscode"));

        var all = XElement.Parse(FetchQueries.AsyncOperations("all", null, DateTime.UtcNow, 5));
        Assert.DoesNotContain(all.Descendants("condition"), c => c.Attribute("attribute")!.Value == "statuscode");

        Assert.Throws<ArgumentException>(() => FetchQueries.AsyncOperations("broken", null, DateTime.UtcNow, 5));
    }

    [Fact]
    public void StepImages_lists_step_ids()
    {
        var ids = new[] { Guid.NewGuid(), Guid.NewGuid() };
        var fetch = XElement.Parse(FetchQueries.StepImages(ids));

        Assert.Equal(ids.Select(i => i.ToString("D")), fetch.Descendants("value").Select(v => v.Value));
    }

    [Theory]
    [InlineData("<fetch><entity name='account'/></fetch>", "50")]
    [InlineData("<fetch count='10'><entity name='account'/></fetch>", "10")]
    [InlineData("<fetch count='5000' page='3'><entity name='account'/></fetch>", "50")]
    [InlineData("<fetch top='5000'><entity name='account'/></fetch>", "50")]
    public void LimitUserFetch_caps_rows(string input, string expectedCount)
    {
        var (entity, xml) = FetchQueries.LimitUserFetch(input, 50);
        var fetch = XElement.Parse(xml);

        Assert.Equal("account", entity);
        Assert.Equal(expectedCount, fetch.Attribute("count")?.Value);
        Assert.Null(fetch.Attribute("top"));
        Assert.Null(fetch.Attribute("page"));
    }

    [Fact]
    public void LimitUserFetch_rejects_dtd() =>
        Assert.Throws<XmlException>(() => FetchQueries.LimitUserFetch("<!DOCTYPE fetch [<!ENTITY x SYSTEM 'file:///c:/windows/win.ini'>]><fetch><entity name='account'>&x;</entity></fetch>", 50));

    [Fact]
    public void LimitUserFetch_requires_fetch_root() =>
        Assert.Throws<ArgumentException>(() => FetchQueries.LimitUserFetch("<query/>", 50));

    private static string? Condition(XElement scope, string attribute) =>
        scope.Descendants("condition").FirstOrDefault(c => c.Attribute("attribute")?.Value == attribute)?.Attribute("value")?.Value;
}
