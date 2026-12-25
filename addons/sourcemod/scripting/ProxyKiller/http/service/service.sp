// =========================================================== //

bool QueryService(ProxyUser pUser, ProxyService service)
{
	g_Logger.PrintFrame();

	char url[MAX_HTTP_URL_LENGTH];
	service.GetUrl(url, sizeof(url));
	ExpandRuntimeVariables(pUser, url, sizeof(url));

	ProxyHTTP http = ProxyKiller_CreateHTTP(url, service.Method, false);

	AddTokenizedParams(http, service.Params, pUser);
	AddTokenizedHeaders(http, service.Headers, pUser);

	ProxyServiceContext ctx = new ProxyServiceContext();
	ctx.User = pUser;
	ctx.Service = service;

	return ProxyKiller_SendHTTPRequest(http, OnService, ctx);
}

// =========================================================== //

public void OnService(ProxyHTTPResponse response, const char[] responseStr, ProxyServiceContext ctx)
{
	g_Logger.PrintFrame();

	if (response.Failure)
	{
		char service[MAX_SERVICE_NAME_LENGTH];
		ctx.Service.GetName(service, sizeof(service));

		g_Logger.ErrorMessage("Error occured while querying service %s", service);
		ctx.Dispose();
		return;
	}

	// A wrong key, a spent quota or a service that is down says nothing about the address, so it isn't cached.
	bool refused = ctx.Service.ExpectedResponse.Type != ResponseType_STATUSCODE
		&& (response.Status < 200 || response.Status > 299);

	if (refused)
	{
		char service[MAX_SERVICE_NAME_LENGTH];
		ctx.Service.GetName(service, sizeof(service));

		g_Logger.ErrorMessage("Service %s answered with status %d, result not cached", service, response.Status);
	}

	// With "notequal" an error body never matches the expected value: it must not count as a proxy either.
	bool result = !refused && GetResultFromResponse(responseStr, response.Status, ctx);

	int client = GetClientOfUserId(ctx.User.UserId);

	Call_OnClientResult(ctx.User, result, false);

	if (!refused && Call_DoClientResultCache(ctx.User, result))
	{
		TryPushCache(ctx.User, ctx.Service, result);
	}

	if (result || g_bBlackListed[client])
	{
		if (Call_DoClientPunishment(ctx.User, false, g_bBlackListed[client]))
		{
			DoPunishment(ctx.User, false, g_bBlackListed[client]);
		}
	}

	if (ctx != null)
	{
		ctx.Dispose();
	}
}

// =========================================================== //