namespace CrmDevMcp;

/// <summary>Connection settings for the CE dev organization, read from environment variables.</summary>
internal sealed record CrmDevOptions(
    Uri OrganizationUrl,
    string ApiVersion,
    string CredentialTarget,
    bool UseProxy,
    int MaxRows,
    TimeSpan Timeout)
{
    public Uri WebApiBaseUrl => new($"{OrganizationUrl.AbsoluteUri.TrimEnd('/')}/api/data/{ApiVersion}/");

    /// <summary>Reads CRM_DEV_URL (required) and the optional CRM_DEV_* overrides.</summary>
    public static CrmDevOptions FromEnvironment(Func<string, string?> getVariable)
    {
        var url = getVariable("CRM_DEV_URL");
        if (string.IsNullOrWhiteSpace(url) || !Uri.TryCreate(url, UriKind.Absolute, out var orgUrl))
        {
            throw new InvalidOperationException("CRM_DEV_URL must be set to the dev org URL, e.g. https://crm.corp.local/DevOrg");
        }

        return new CrmDevOptions(
            orgUrl,
            getVariable("CRM_DEV_API_VERSION") is { Length: > 0 } version ? version : "v9.0",
            getVariable("CRM_DEV_CREDENTIAL") is { Length: > 0 } target ? target : "CrmDev:read",
            string.Equals(getVariable("CRM_DEV_USE_PROXY"), "true", StringComparison.OrdinalIgnoreCase),
            int.TryParse(getVariable("CRM_DEV_MAX_ROWS"), out var maxRows) && maxRows > 0 ? maxRows : 50,
            TimeSpan.FromSeconds(int.TryParse(getVariable("CRM_DEV_TIMEOUT_SECONDS"), out var seconds) && seconds > 0 ? seconds : 60));
    }
}
