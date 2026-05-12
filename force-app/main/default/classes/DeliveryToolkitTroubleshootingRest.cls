@RestResource(urlMapping='/delivery-toolkit/v1/troubleshooting/*')
global with sharing class DeliveryToolkitTroubleshootingRest {
    global class RestException extends Exception {
    }

    global class RunRequest {
        public String message;
        public String provider;
        public String model;
        public Boolean writeApproved;
    }

    global class RunResponse {
        public AgentProviderConfig config;
        public List<AgentEvent> events;

        public RunResponse(AgentProviderConfig config, List<AgentEvent> events) {
            this.config = config;
            this.events = events == null ? new List<AgentEvent>() : events;
        }
    }

    global class ErrorResponse {
        public String message;

        public ErrorResponse(String message) {
            this.message = message;
        }
    }

    @HttpPost
    global static void doPost() {
        handleRequest('POST');
    }

    @HttpGet
    global static void doGet() {
        handleRequest('GET');
    }

    private static void handleRequest(String method) {
        RestResponse response = ensureResponse();
        response.addHeader('Content-Type', 'application/json');

        try {
            List<String> parts = getPathParts();
            if (method == 'GET' && parts.size() == 1 && parts[0] == 'config') {
                writeJson(response, 200, AgentProviderConfig.defaultConfig());
                return;
            }

            if (method == 'POST' && parts.size() == 1 && parts[0] == 'run') {
                writeJson(response, 200, runTroubleshooting(parseRunRequest()));
                return;
            }

            throw new RestException('No troubleshooting route matched ' + method + ' ' + String.join(parts, '/') + '.');
        } catch (RestException ex) {
            writeError(response, 400, ex.getMessage());
        } catch (Exception ex) {
            writeError(response, 500, ex.getMessage());
        }
    }

    private static RunResponse runTroubleshooting(RunRequest request) {
        String message = normalize(request == null ? null : request.message);
        if (String.isBlank(message)) {
            throw new RestException('message is required.');
        }

        AgentProviderConfig config = AgentProviderConfig.defaultConfig();
        config.applyOverrides(
            request == null ? null : request.provider,
            request == null ? null : request.model
        );

        List<AgentEvent> events = AgentProviderFactory.create(config).runTurn(
            new AgentTurn(message, request == null ? false : request.writeApproved),
            new AgentToolRegistry()
        );
        return new RunResponse(config, events);
    }

    private static RunRequest parseRunRequest() {
        RestRequest request = RestContext.request;
        if (request == null || request.requestBody == null) {
            return new RunRequest();
        }
        String body = request.requestBody.toString();
        if (String.isBlank(body)) {
            return new RunRequest();
        }
        try {
            RunRequest parsed = (RunRequest) JSON.deserialize(body, RunRequest.class);
            return parsed == null ? new RunRequest() : parsed;
        } catch (Exception ex) {
            throw new RestException('Malformed troubleshooting request body.');
        }
    }

    private static List<String> getPathParts() {
        String uri = RestContext.request == null ? '' : RestContext.request.requestURI;
        String marker = '/delivery-toolkit/v1/troubleshooting/';
        Integer markerIndex = uri.indexOf(marker);
        String tail = markerIndex >= 0 ? uri.substring(markerIndex + marker.length()) : '';
        Integer queryIndex = tail.indexOf('?');
        if (queryIndex >= 0) {
            tail = tail.substring(0, queryIndex);
        }
        List<String> parts = new List<String>();
        for (String rawPart : tail.split('/')) {
            String part = normalize(rawPart);
            if (String.isNotBlank(part)) {
                parts.add(EncodingUtil.urlDecode(part, 'UTF-8'));
            }
        }
        return parts;
    }

    private static RestResponse ensureResponse() {
        if (RestContext.response == null) {
            RestContext.response = new RestResponse();
        }
        return RestContext.response;
    }

    private static void writeJson(RestResponse response, Integer statusCode, Object value) {
        response.statusCode = statusCode;
        response.responseBody = Blob.valueOf(JSON.serialize(value));
    }

    private static void writeError(RestResponse response, Integer statusCode, String message) {
        writeJson(
            response,
            statusCode,
            new ErrorResponse(
                String.isBlank(message) ? 'Troubleshooting request failed.' : message
            )
        );
    }

    private static String normalize(String value) {
        return String.valueOf(value == null ? '' : value).trim();
    }
}