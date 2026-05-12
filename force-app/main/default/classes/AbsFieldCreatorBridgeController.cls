public with sharing class AbsFieldCreatorBridgeController {
    @RemoteAction
    public static AbsFieldCreatorTypes.CreateFieldResult createCustomField(
        String requestJson
    ) {
        return AbsFieldCreatorController.createCustomField(requestJson);
    }

    @RemoteAction
    public static AbsFieldCreatorTypes.CreateFieldResult createCustomFieldWithSession(
        String requestJson,
        String sessionId
    ) {
        return new AbsFieldCreatorService().createCustomFieldWithSession(
            parseCreateFieldRequest(requestJson),
            sessionId
        );
    }

    @RemoteAction
    public static AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFields(
        List<String> fieldFullNames
    ) {
        return AbsFieldCreatorController.deleteCustomFields(fieldFullNames);
    }

    @RemoteAction
    public static AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFieldsWithSession(
        List<String> fieldFullNames,
        String sessionId
    ) {
        return new AbsFieldCreatorService().deleteCustomFieldsWithSession(
            fieldFullNames,
            sessionId
        );
    }

    private static AbsFieldCreatorTypes.CreateFieldRequest parseCreateFieldRequest(
        String requestJson
    ) {
        if (String.isBlank(requestJson)) {
            return new AbsFieldCreatorTypes.CreateFieldRequest();
        }
        AbsFieldCreatorTypes.CreateFieldRequest request =
            (AbsFieldCreatorTypes.CreateFieldRequest) JSON.deserialize(
                requestJson,
                AbsFieldCreatorTypes.CreateFieldRequest.class
            );
        return request == null
            ? new AbsFieldCreatorTypes.CreateFieldRequest()
            : request;
    }
}