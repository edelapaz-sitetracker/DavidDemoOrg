public inherited sharing class AutomatedDocGenAuthService {
    @TestVisible
    private static final String DEFAULT_SETTINGS_DEVELOPER_NAME = 'Settings';

    @TestVisible
    private static final String OAUTH_TOKEN_PATH = '/services/oauth2/token';

    public class AuthException extends Exception {}

    public class OAuthTokenResponse {
        public String access_token;
        public String token_type;
        public String scope;
        public String instance_url;
        public String issued_at;
        public String id;
        public String signature;
    }

    public static String getApiAccessToken() {
        return getApiAccessToken(DEFAULT_SETTINGS_DEVELOPER_NAME);
    }

    public static String getApiAccessToken(String settingsDeveloperName) {
        Automated_DocGen_Setting__mdt setting = getSettings(settingsDeveloperName);
        validateAuthSettings(setting, settingsDeveloperName);

        HttpRequest req = new HttpRequest();
        req.setEndpoint(buildTokenEndpoint());
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(60000);
        req.setBody(buildRequestBody(setting.Client_Id__c, setting.Client_Secret__c));

        Http http = new Http();
        HttpResponse res;

        try {
            res = http.send(req);
        } catch (Exception e) {
            throw new AuthException('Failed to call OAuth token endpoint: ' + e.getMessage());
        }

        if (res == null) {
            throw new AuthException('No response returned from OAuth token endpoint.');
        }

        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuthException(buildOAuthErrorMessage(res));
        }

        OAuthTokenResponse tokenResponse;
        try {
            tokenResponse = (OAuthTokenResponse) JSON.deserialize(res.getBody(), OAuthTokenResponse.class);
        } catch (Exception e) {
            throw new AuthException(
                'Unable to parse OAuth token response: ' + e.getMessage() +
                '. Response body: ' + abbreviate(res.getBody(), 1000)
            );
        }

        if (tokenResponse == null || String.isBlank(tokenResponse.access_token)) {
            throw new AuthException(
                'OAuth token response did not include an access_token. Response body: ' +
                abbreviate(res.getBody(), 1000)
            );
        }

        return tokenResponse.access_token;
    }

    public static Automated_DocGen_Setting__mdt getSettings() {
        return getSettings(DEFAULT_SETTINGS_DEVELOPER_NAME);
    }

    public static Automated_DocGen_Setting__mdt getSettings(String settingsDeveloperName) {
        String developerName = normalizeSettingsDeveloperName(settingsDeveloperName);

        Automated_DocGen_Setting__mdt setting = Automated_DocGen_Setting__mdt.getInstance(developerName);
        if (setting == null) {
            throw new AuthException(
                'Automated DocGen Setting not found. Expected Custom Metadata record Developer Name: ' +
                developerName
            );
        }

        return setting;
    }

    @TestVisible
    private static void validateAuthSettings(
        Automated_DocGen_Setting__mdt setting,
        String settingsDeveloperName
    ) {
        List<String> missingFields = new List<String>();

        if (setting == null) {
            throw new AuthException(
                'Automated DocGen Setting not found. Expected Custom Metadata record Developer Name: ' +
                normalizeSettingsDeveloperName(settingsDeveloperName)
            );
        }

        if (String.isBlank(setting.Client_Id__c)) {
            missingFields.add('Client_Id__c');
        }

        if (String.isBlank(setting.Client_Secret__c)) {
            missingFields.add('Client_Secret__c');
        }

        if (!missingFields.isEmpty()) {
            throw new AuthException(
                'Missing required OAuth fields on Automated DocGen Setting "' +
                normalizeSettingsDeveloperName(settingsDeveloperName) +
                '": ' + String.join(missingFields, ', ')
            );
        }
    }

    @TestVisible
    private static String buildTokenEndpoint() {
        return Url.getOrgDomainUrl().toExternalForm() + OAUTH_TOKEN_PATH;
    }

    @TestVisible
    private static String buildRequestBody(String clientId, String clientSecret) {
        List<String> params = new List<String>{
            'grant_type=' + EncodingUtil.urlEncode('client_credentials', 'UTF-8'),
            'client_id=' + EncodingUtil.urlEncode(clientId, 'UTF-8'),
            'client_secret=' + EncodingUtil.urlEncode(clientSecret, 'UTF-8')
        };

        return String.join(params, '&');
    }

    @TestVisible
    private static String buildOAuthErrorMessage(HttpResponse res) {
        String details = null;
        String body = res.getBody();

        try {
            Object parsed = JSON.deserializeUntyped(body);
            Map<String, Object> parsedMap = (Map<String, Object>) parsed;

            List<String> parts = new List<String>();

            if (parsedMap.containsKey('error') && parsedMap.get('error') != null) {
                parts.add(String.valueOf(parsedMap.get('error')));
            }
            if (parsedMap.containsKey('error_description') && parsedMap.get('error_description') != null) {
                parts.add(String.valueOf(parsedMap.get('error_description')));
            }
            if (parsedMap.containsKey('message') && parsedMap.get('message') != null) {
                parts.add(String.valueOf(parsedMap.get('message')));
            }

            if (!parts.isEmpty()) {
                details = String.join(parts, ' - ');
            }
        } catch (Exception ignored) {
            // Fall back to raw body below.
        }

        if (String.isBlank(details)) {
            details = abbreviate(body, 1000);
        }

        return 'OAuth token request failed. Status=' +
            res.getStatusCode() +
            ' ' +
            res.getStatus() +
            '. Details=' +
            details;
    }

    @TestVisible
    private static String normalizeSettingsDeveloperName(String settingsDeveloperName) {
        return String.isBlank(settingsDeveloperName)
            ? DEFAULT_SETTINGS_DEVELOPER_NAME
            : settingsDeveloperName.trim();
    }

    @TestVisible
    private static String abbreviate(String input, Integer maxLength) {
        if (input == null) {
            return null;
        }
        if (maxLength == null || maxLength <= 0 || input.length() <= maxLength) {
            return input;
        }
        return input.substring(0, maxLength) + '...';
    }
}