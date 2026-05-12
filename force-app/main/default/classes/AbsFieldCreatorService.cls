public with sharing class AbsFieldCreatorService {
    private static final String API_VERSION = '62.0';
    private static final Integer CALLOUT_TIMEOUT_MS = 120000;
    private static final Set<String> NUMERIC_TYPES = new Set<String>{
        'Number',
        'Percent',
        'Currency'
    };
    private static final List<String> SCOUT_FIELD_TYPES = new List<String>{
        'Text',
        'Textarea',
        'Number',
        'Percent',
        'Currency',
        'Checkbox',
        'Date',
        'DateTime',
        'Picklist',
        'Multiselect Picklist',
        'Lookup',
        'MasterDetail',
        'Formula'
    };
    private static final Set<String> NON_FIELD_CONFIG_STANDARD_OBJECTS =
        new Set<String>{
            'acceptedeventrelation',
            'accountcontactrole',
            'accountpartner',
            'apexclass',
            'apexcomponent',
            'apexlog',
            'apexpage',
            'apextestqueueitem',
            'apextestresult',
            'apextestrunresult',
            'apextrigger',
            'appdefinition',
            'appmenuitem',
            'attachedcontentdocument',
            'attachment',
            'authsession',
            'backgroundoperation',
            'businessprocess',
            'combinedattachment',
            'contentasset',
            'contentdistribution',
            'contentdocument',
            'contentdocumentlink',
            'contentfolder',
            'contentnote',
            'contentversion',
            'contentworkspace',
            'contentworkspacedoc',
            'cronjobdetail',
            'crontrigger',
            'dashboard',
            'dashboardcomponent',
            'document',
            'entitydefinition',
            'fielddefinition',
            'fieldpermissions',
            'flexqueueitem',
            'flowinterview',
            'folder',
            'group',
            'groupmember',
            'loginhistory',
            'logingeo',
            'objectpermissions',
            'organization',
            'ownedcontentdocument',
            'packagelicense',
            'permissionset',
            'permissionsetassignment',
            'permissionsetgroup',
            'permissionsetlicense',
            'processdefinition',
            'processinstance',
            'queueitem',
            'queuesobject',
            'recordtype',
            'setupaudittrail',
            'setupentityaccess',
            'userappinfo',
            'userappmenucustomization',
            'userlogin',
            'userpackagelicense',
            'userpermissionaccess',
            'userpreference',
            'userrecordaccess',
            'userrole'
        };
    private static final List<String> NON_FIELD_CONFIG_STANDARD_PREFIXES =
        new List<String>{
            'apex',
            'auth',
            'collaboration',
            'content',
            'cron',
            'dashboard',
            'eventbus',
            'flow',
            'login',
            'processinstance',
            'setup',
            'userapp',
            'userlogin',
            'userpackage',
            'userpermission',
            'userpreference',
            'userrecordaccess'
        };

    @TestVisible static String sessionIdOverride;
    @TestVisible static String orgBaseUrlOverride;

    public class FieldCreatorException extends Exception {
    }

    public List<AbsFieldCreatorTypes.ObjectOption> listObjects() {
        List<AbsFieldCreatorTypes.ObjectOption> out =
            new List<AbsFieldCreatorTypes.ObjectOption>();
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

        for (String apiKey : globalDescribe.keySet()) {
            Schema.DescribeSObjectResult describe =
                globalDescribe.get(apiKey).getDescribe();
            String apiName = describe.getName();
            if (isNoiseObject(apiName, describe)) {
                continue;
            }

            Boolean include =
                describe.isCustom() ||
                (describe.isCreateable() && describe.isUpdateable() && describe.isDeletable());
            if (!include) {
                continue;
            }

            AbsFieldCreatorTypes.ObjectOption option =
                new AbsFieldCreatorTypes.ObjectOption();
            option.apiName = apiName;
            option.label = String.isBlank(describe.getLabel())
                ? apiName
                : describe.getLabel();
            option.keyPrefix = describe.getKeyPrefix();
            option.namespace = extractNamespace(apiName);
            option.custom = describe.isCustom();
            option.createable = describe.isCreateable();
            option.updateable = describe.isUpdateable();
            option.deletable = describe.isDeletable();
            out.add(option);
        }

        out.sort();
        return out;
    }

    public AbsFieldCreatorTypes.DescribeResult describeObject(String objectApiName) {
        String objectApi = normalizeRequired(objectApiName, 'Missing object API name.');
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApi);
        if (objectType == null) {
            throw new FieldCreatorException('Object not found: ' + objectApi);
        }

        Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
        objectApi = objectDescribe.getName();
        AbsFieldCreatorTypes.DescribeResult result =
            new AbsFieldCreatorTypes.DescribeResult();
        result.apiName = objectApi;
        result.label = String.isBlank(objectDescribe.getLabel())
            ? objectApi
            : objectDescribe.getLabel();

        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
        for (String fieldApi : fields.keySet()) {
            Schema.DescribeFieldResult fieldDescribe = fields.get(fieldApi).getDescribe();
            AbsFieldCreatorTypes.FieldInfo info = new AbsFieldCreatorTypes.FieldInfo();
            info.apiName = fieldDescribe.getName();
            info.label = fieldDescribe.getLabel();
            info.type = toUiFieldType(fieldDescribe);
            info.custom = fieldDescribe.isCustom();
            info.calculated = fieldDescribe.isCalculated();
            info.createable = fieldDescribe.isCreateable();
            info.updateable = fieldDescribe.isUpdateable();
            info.nillable = fieldDescribe.isNillable();
            info.length = fieldDescribe.getLength();
            info.precision = fieldDescribe.getPrecision();
            info.scale = fieldDescribe.getScale();
            info.inlineHelpText = fieldDescribe.getInlineHelpText();
            info.description = '';
            info.relationshipName = fieldDescribe.getRelationshipName();

            for (Schema.SObjectType referenceType : fieldDescribe.getReferenceTo()) {
                info.referenceTo.add(referenceType.getDescribe().getName());
            }
            for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
                if (entry.isActive()) {
                    info.picklistValues.add(entry.getValue());
                }
            }
            result.fields.add(info);
        }

        result.fields.sort();
        return result;
    }

    public AbsFieldCreatorTypes.GrantTargetsResult listGrantTargets() {
        AbsFieldCreatorTypes.GrantTargetsResult result =
            new AbsFieldCreatorTypes.GrantTargetsResult();

        for (PermissionSet row : [
            SELECT Id,
                Name,
                Label,
                IsOwnedByProfile,
                ProfileId,
                Profile.Name,
                IsCustom,
                NamespacePrefix,
                LicenseId
            FROM PermissionSet
        ]) {
            AbsFieldCreatorTypes.GrantTarget target =
                new AbsFieldCreatorTypes.GrantTarget();
            target.id = row.Id;
            target.name = row.Name;
            target.label = String.isBlank(row.Label) ? row.Name : row.Label;
            target.isOwnedByProfile = row.IsOwnedByProfile;
            target.profileId = row.ProfileId;
            target.profileName = row.Profile == null ? '' : row.Profile.Name;
            target.isCustom = row.IsCustom;
            target.namespacePrefix = row.NamespacePrefix;
            target.licenseName = '';
            target.objectEligibilityRequired =
                row.IsOwnedByProfile ||
                row.ProfileId != null ||
                row.LicenseId != null;

            if (row.IsOwnedByProfile || row.ProfileId != null) {
                target.label = String.isBlank(target.profileName)
                    ? target.label
                    : target.profileName;
                result.profiles.add(target);
            } else if (row.IsCustom && String.isBlank(row.NamespacePrefix)) {
                result.permissionSets.add(target);
            }
        }

        hydrateGrantTargetObjectEligibility(result.permissionSets);
        hydrateGrantTargetObjectEligibility(result.profiles);
        result.permissionSets.sort();
        result.profiles.sort();
        return result;
    }

    private static void hydrateGrantTargetObjectEligibility(
        List<AbsFieldCreatorTypes.GrantTarget> targets
    ) {
        Set<String> parentIds = new Set<String>();
        for (AbsFieldCreatorTypes.GrantTarget target : targets) {
            if (target != null && target.objectEligibilityRequired == true) {
                parentIds.add(target.id);
            }
        }
        if (parentIds.isEmpty()) {
            return;
        }

        Map<String, Set<String>> objectApisByParentId = new Map<String, Set<String>>();
        for (ObjectPermissions row : [
            SELECT ParentId, SObjectType
            FROM ObjectPermissions
            WHERE ParentId IN :parentIds
        ]) {
            String parentId = String.valueOf(row.ParentId);
            if (!objectApisByParentId.containsKey(parentId)) {
                objectApisByParentId.put(parentId, new Set<String>());
            }
            objectApisByParentId.get(parentId).add(row.SObjectType);
        }

        for (AbsFieldCreatorTypes.GrantTarget target : targets) {
            Set<String> objectApis = objectApisByParentId.get(target.id);
            if (objectApis == null || objectApis.isEmpty()) {
                target.eligibleObjectApiNames = new List<String>();
            } else {
                target.eligibleObjectApiNames = new List<String>(objectApis);
                target.eligibleObjectApiNames.sort();
            }
        }
    }

    public AbsFieldCreatorTypes.CreateFieldResult createCustomField(
        AbsFieldCreatorTypes.CreateFieldRequest request
    ) {
        if (request == null) {
            throw new FieldCreatorException('Missing request.');
        }

        String objectApiName = normalizeRequired(
            request.objectApiName,
            'Missing object API name.'
        );
        AbsFieldCreatorTypes.FieldRow field = request.field;
        if (field == null) {
            throw new FieldCreatorException('Missing field.');
        }
        String fieldApi = normalizeRequired(field.api, 'Missing field API name.');
        if (!fieldApi.endsWith('__c')) {
            throw new FieldCreatorException('Custom field API name must end with __c.');
        }

        String referenceTo = resolveReferenceToApiName(field.referenceTo);
        Map<String, Object> metadata = createCustomFieldMetadata(
            field,
            objectApiName,
            referenceTo
        );
        String metadataType = (String) metadata.get('type');
        String fullName = objectApiName + '.' + fieldApi;

        if ('MasterDetail'.equals(metadataType) && !objectApiName.endsWith('__c')) {
            AbsFieldCreatorTypes.CreateFieldResult result =
                new AbsFieldCreatorTypes.CreateFieldResult();
            result.success = false;
            result.fullName = fullName;
            result.error = 'Master-detail fields can only be created on custom objects.';
            return result;
        }

        if (
            ('Lookup'.equals(metadataType) || 'MasterDetail'.equals(metadataType)) &&
            String.isBlank((String) metadata.get('referenceTo'))
        ) {
            AbsFieldCreatorTypes.CreateFieldResult result =
                new AbsFieldCreatorTypes.CreateFieldResult();
            result.success = false;
            result.fullName = fullName;
            result.error = metadataType + ' referenceTo is required.';
            return result;
        }

        String body =
            '<met:createMetadata xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">' +
            '<met:metadata xsi:type="met:CustomField">' +
            buildCustomFieldMetadataXml(fullName, metadata) +
            '</met:metadata>' +
            '</met:createMetadata>';

        try {
            String response = sendMetadataSoap('createMetadata', body);
            List<Map<String, String>> results = parseMetadataResults(response);
            if (results.isEmpty()) {
                AbsFieldCreatorTypes.CreateFieldResult emptyResult =
                    new AbsFieldCreatorTypes.CreateFieldResult();
                emptyResult.success = false;
                emptyResult.fullName = fullName;
                emptyResult.error = 'Metadata API returned no create result.';
                emptyResult.debug = summarizeDebugText(response, 2000);
                return emptyResult;
            }

            Map<String, String> saveResult = results[0];

            if ('true'.equalsIgnoreCase(saveResult.get('success'))) {
                AbsFieldCreatorTypes.CreateFieldResult success =
                    buildCreateSuccessResult(
                        objectApiName,
                        fieldApi,
                        fullName,
                        false,
                        saveResult.get('id'),
                        saveResult.get('message')
                    );
                success.debug = JSON.serialize(saveResult);
                return success;
            }

            String message = firstNonBlank(
                saveResult.get('message'),
                saveResult.get('statusCode'),
                'Create failed.'
            );
            if (looksDuplicate(message)) {
                AbsFieldCreatorTypes.CreateFieldResult duplicateResult =
                    buildDuplicateResult(objectApiName, fieldApi, fullName, message);
                if (duplicateResult.success) {
                    return duplicateResult;
                }
            }

            AbsFieldCreatorTypes.CreateFieldResult failure =
                new AbsFieldCreatorTypes.CreateFieldResult();
            failure.success = false;
            failure.fullName = fullName;
            failure.error = message;
            failure.debug = JSON.serialize(saveResult);
            return failure;
        } catch (Exception ex) {
            String message = ex.getMessage();
            if (looksDuplicate(message)) {
                AbsFieldCreatorTypes.CreateFieldResult duplicateResult =
                    buildDuplicateResult(objectApiName, fieldApi, fullName, message);
                if (duplicateResult.success) {
                    return duplicateResult;
                }
            }
            throw ex;
        }
    }

    public AbsFieldCreatorTypes.CreateFieldResult createCustomFieldWithSession(
        AbsFieldCreatorTypes.CreateFieldRequest request,
        String sessionId
    ) {
        String previousSessionId = sessionIdOverride;
        try {
            sessionIdOverride = sessionId;
            return createCustomField(request);
        } finally {
            sessionIdOverride = previousSessionId;
        }
    }

    public AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFields(
        List<String> fieldFullNames
    ) {
        List<String> fullNames = uniqueStrings(fieldFullNames);
        AbsFieldCreatorTypes.DeleteFieldsResult result =
            new AbsFieldCreatorTypes.DeleteFieldsResult();
        if (fullNames.isEmpty()) {
            result.success = true;
            result.message = 'Deleted.';
            return result;
        }

        List<String> fullNameTags = new List<String>();
        for (String fullName : fullNames) {
            fullNameTags.add('<met:fullNames>' + escapeXml(fullName) + '</met:fullNames>');
        }
        String body =
            '<met:deleteMetadata>' +
            '<met:type>CustomField</met:type>' +
            String.join(fullNameTags, '') +
            '</met:deleteMetadata>';

        String response = sendMetadataSoap('deleteMetadata', body);
        List<Map<String, String>> deleteResults = parseMetadataResults(response);
        if (deleteResults.isEmpty()) {
            result.errors.add('Metadata API returned no delete result.');
            result.success = false;
            result.message = 'Delete completed with one or more errors.';
            return result;
        }

        Integer index = 0;
        for (Map<String, String> deleteResult : deleteResults) {
            String resultFullName = firstNonBlank(
                deleteResult.get('fullName'),
                index < fullNames.size() ? fullNames[index] : '',
                'CustomField'
            );
            if ('true'.equalsIgnoreCase(deleteResult.get('success'))) {
                result.deleted.add(resultFullName);
            } else {
                result.errors.add(
                    resultFullName +
                    ' - ' +
                    firstNonBlank(
                        deleteResult.get('message'),
                        deleteResult.get('statusCode'),
                        'Delete failed.'
                    )
                );
            }
            index++;
        }

        result.success = result.errors.isEmpty();
        result.message = result.success
            ? 'Deleted.'
            : 'Delete completed with one or more errors.';
        return result;
    }

    public AbsFieldCreatorTypes.DeleteFieldsResult deleteCustomFieldsWithSession(
        List<String> fieldFullNames,
        String sessionId
    ) {
        String previousSessionId = sessionIdOverride;
        try {
            sessionIdOverride = sessionId;
            return deleteCustomFields(fieldFullNames);
        } finally {
            sessionIdOverride = previousSessionId;
        }
    }

    public AbsFieldCreatorTypes.FieldPermissionResult upsertFieldPermissions(
        AbsFieldCreatorTypes.FieldPermissionRequest request
    ) {
        AbsFieldCreatorTypes.FieldPermissionResult result =
            new AbsFieldCreatorTypes.FieldPermissionResult();
        if (request == null) {
            result.error = 'Missing request.';
            return result;
        }

        List<String> parentIds = uniqueStrings(request.parentIds);
        List<String> fields = uniqueStrings(request.fields);
        Boolean permissionsEdit = request.permissionsEdit == true;
        Boolean permissionsRead = request.permissionsRead == true || permissionsEdit;

        if (parentIds.isEmpty()) {
            result.error = 'Missing parentIds.';
            return result;
        }
        if (fields.isEmpty()) {
            result.error = 'Missing fields.';
            return result;
        }
        if (!permissionsRead && !permissionsEdit) {
            result.error = 'At least one permission must be selected.';
            return result;
        }

        Map<String, FieldPermissions> existingByKey =
            new Map<String, FieldPermissions>();
        for (FieldPermissions existing : [
            SELECT Id, ParentId, SobjectType, Field, PermissionsRead, PermissionsEdit
            FROM FieldPermissions
            WHERE ParentId IN :parentIds AND Field IN :fields
        ]) {
            existingByKey.put(existing.ParentId + '::' + existing.Field, existing);
        }

        Map<String, String> accessTargetLabelByParentId =
            accessTargetLabelsForParents(parentIds);
        List<FieldPermissions> toInsert = new List<FieldPermissions>();
        List<FieldPermissions> toUpdate = new List<FieldPermissions>();

        for (String parentId : parentIds) {
            for (String fieldName : fields) {
                Integer dotIndex = fieldName.indexOf('.');
                if (dotIndex <= 0) {
                    continue;
                }
                String key = parentId + '::' + fieldName;
                FieldPermissions existing = existingByKey.get(key);
                if (existing == null) {
                    FieldPermissions nextPermission = new FieldPermissions();
                    nextPermission.ParentId = parentId;
                    nextPermission.SobjectType = fieldName.substring(0, dotIndex);
                    nextPermission.Field = fieldName;
                    nextPermission.PermissionsRead = permissionsRead;
                    nextPermission.PermissionsEdit = permissionsEdit;
                    toInsert.add(nextPermission);
                } else if (
                    existing.PermissionsRead == permissionsRead &&
                    existing.PermissionsEdit == permissionsEdit
                ) {
                    result.skipped++;
                } else {
                    existing.PermissionsRead = permissionsRead;
                    existing.PermissionsEdit = permissionsEdit;
                    toUpdate.add(existing);
                }
            }
        }

        if (!toInsert.isEmpty()) {
            Integer index = 0;
            for (Database.SaveResult saveResult : Database.insert(toInsert, false)) {
                if (saveResult.isSuccess()) {
                    result.created++;
                } else if (
                    allErrorsAreLicenseSObjectTypeErrors(saveResult.getErrors())
                ) {
                    result.skipped++;
                    addLicenseWarning(
                        result,
                        toInsert[index].SobjectType,
                        accessTargetLabelByParentId.get(
                            String.valueOf(toInsert[index].ParentId)
                        )
                    );
                } else {
                    result.errors.add(joinDmlErrors('Create failed', saveResult.getErrors()));
                }
                index++;
            }
        }
        if (!toUpdate.isEmpty()) {
            Integer index = 0;
            for (Database.SaveResult saveResult : Database.update(toUpdate, false)) {
                if (saveResult.isSuccess()) {
                    result.updated++;
                } else if (
                    allErrorsAreLicenseSObjectTypeErrors(saveResult.getErrors())
                ) {
                    result.skipped++;
                    addLicenseWarning(
                        result,
                        toUpdate[index].SobjectType,
                        accessTargetLabelByParentId.get(
                            String.valueOf(toUpdate[index].ParentId)
                        )
                    );
                } else {
                    result.errors.add(joinDmlErrors('Update failed', saveResult.getErrors()));
                }
                index++;
            }
        }

        result.success = result.errors.isEmpty();
        return result;
    }

    public List<AbsFieldCreatorTypes.FieldPermissionStatus> verifyFieldPermissions(
        List<String> parentIds,
        List<String> fields
    ) {
        List<String> normalizedParentIds = uniqueStrings(parentIds);
        List<String> normalizedFields = uniqueStrings(fields);
        List<AbsFieldCreatorTypes.FieldPermissionStatus> out =
            new List<AbsFieldCreatorTypes.FieldPermissionStatus>();
        if (normalizedParentIds.isEmpty() || normalizedFields.isEmpty()) {
            return out;
        }

        for (FieldPermissions row : [
            SELECT ParentId, Field, PermissionsRead, PermissionsEdit
            FROM FieldPermissions
            WHERE ParentId IN :normalizedParentIds AND Field IN :normalizedFields
        ]) {
            AbsFieldCreatorTypes.FieldPermissionStatus status =
                new AbsFieldCreatorTypes.FieldPermissionStatus();
            status.parentId = row.ParentId;
            status.field = row.Field;
            status.permissionsRead = row.PermissionsRead;
            status.permissionsEdit = row.PermissionsEdit;
            out.add(status);
        }
        return out;
    }

    public List<AbsFieldCreatorTypes.ExistingFieldResult> checkExistingCustomFields(
        List<String> fieldFullNames
    ) {
        List<AbsFieldCreatorTypes.ExistingFieldResult> out =
            new List<AbsFieldCreatorTypes.ExistingFieldResult>();
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

        for (String fullName : uniqueStrings(fieldFullNames)) {
            AbsFieldCreatorTypes.ExistingFieldResult result =
                new AbsFieldCreatorTypes.ExistingFieldResult();
            result.fullName = fullName;
            Integer dotIndex = fullName == null ? -1 : fullName.lastIndexOf('.');
            if (dotIndex > 0 && dotIndex < fullName.length() - 1) {
                String objectApi = fullName.substring(0, dotIndex);
                String fieldApi = fullName.substring(dotIndex + 1);
                Schema.SObjectType objectType = globalDescribe.get(objectApi);
                if (objectType != null) {
                    result.exists = objectType.getDescribe().fields.getMap().containsKey(fieldApi);
                }
            }
            out.add(result);
        }
        return out;
    }

    public AbsFieldCreatorTypes.ScoutResponse generateScoutRows(
        String prompt,
        String contextJson
    ) {
        return generateScoutRows(
            prompt,
            contextJson,
            new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
        );
    }

    public AbsFieldCreatorTypes.ScoutResponse generateScoutRows(
        String prompt,
        String contextJson,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        String mode = getScoutModeFromContext(contextJson);
        List<String> allowedTypes = getScoutAllowedTypesFromContext(contextJson);
        String message = String.join(
            new List<String>{
                'You are generating rows for Delivery Toolkit Field Creator.',
                'Return only JSON.',
                'Return an array of field row objects.',
                buildScoutRowsModeInstruction(mode, allowedTypes),
                'Allowed keys: objectApi, label, api, type, length, scale, picklistValues, referenceTo, childRelationshipName, helpText, description, formula, formulaReturnType, required, unique, externalId.',
                'Use Salesforce custom field API names ending in __c.',
                buildScoutRowsAllowedTypesLine(mode, allowedTypes),
                '',
                'Current Field Creator context:',
                String.isBlank(contextJson) ? '{}' : contextJson,
                '',
                'User request:',
                normalizeRequired(prompt, 'Enter a request before generating.')
            },
            '\n'
        );
        return sendScout(message, files);
    }

    public AbsFieldCreatorTypes.ScoutResponse generateScoutFormula(
        String prompt,
        String contextJson
    ) {
        return generateScoutFormula(
            prompt,
            contextJson,
            new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
        );
    }

    public AbsFieldCreatorTypes.ScoutResponse generateScoutFormula(
        String prompt,
        String contextJson,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        String message = String.join(
            new List<String>{
                'You are updating one Salesforce Field Creator formula row.',
                'Return only JSON.',
                'Return one object with keys formula, formulaReturnType, helpText, description.',
                'Do not include markdown.',
                '',
                'Current formula context:',
                String.isBlank(contextJson) ? '{}' : contextJson,
                '',
                'User request:',
                normalizeRequired(prompt, 'Enter a request before generating.')
            },
            '\n'
        );
        return sendScout(message, files);
    }

    public AbsFieldCreatorTypes.ScoutResponse enhanceScoutPrompt(
        String prompt,
        String contextJson,
        String mode
    ) {
        String normalizedMode = String.isBlank(mode) ? 'build' : mode.trim().toLowerCase();
        String taskLine;
        if (normalizedMode == 'formula') {
            taskLine =
                'Improve this into a concise request for Scout to create or revise one Salesforce formula field.';
        } else if (normalizedMode == 'build-formula') {
            taskLine =
                'Improve this into a concise request for Scout to create only Salesforce formula field rows.';
        } else if (normalizedMode == 'build-relationship') {
            taskLine =
                'Improve this into a concise request for Scout to create only Salesforce lookup or master-detail relationship field rows.';
        } else if (normalizedMode == 'build-core') {
            taskLine =
                'Improve this into a concise request for Scout to create only non-formula, non-relationship Salesforce custom field rows.';
        } else {
            taskLine =
                'Improve this into a concise request for Scout to create Salesforce custom field rows.';
        }
        String message = String.join(
            new List<String>{
                'You are editing text that will be placed back into the Field Creator Scout request box before generation.',
                taskLine,
                'Keep the user intent, object names, field names, labels, types, formulas, and constraints.',
                'Add practical missing detail only when it makes the request clearer.',
                'Do not generate fields or formulas yet.',
                'Do not include markdown, headings, commentary, or explanations.',
                'Return only the improved request text.',
                '',
                'Current Field Creator context for background only:',
                String.isBlank(contextJson) ? '{}' : contextJson,
                '',
                'User request:',
                normalizeRequired(prompt, 'Enter a request before enhancing.')
            },
            '\n'
        );
        return sendScout(message);
    }

    private static String getScoutModeFromContext(String contextJson) {
        if (String.isBlank(contextJson)) {
            return '';
        }
        try {
            Object parsed = JSON.deserializeUntyped(contextJson);
            if (!(parsed instanceof Map<String, Object>)) {
                return '';
            }
            Map<String, Object> context = (Map<String, Object>) parsed;
            return firstNonBlank(
                    stringValue(context.get('aiMode')),
                    stringValue(context.get('mode')),
                    stringValue(context.get('fieldSection')),
                    ''
                )
                .trim()
                .toLowerCase();
        } catch (Exception ex) {
            return '';
        }
    }

    private static List<String> getScoutAllowedTypesFromContext(String contextJson) {
        List<String> out = new List<String>();
        if (String.isBlank(contextJson)) {
            return out;
        }
        try {
            Object parsed = JSON.deserializeUntyped(contextJson);
            if (!(parsed instanceof Map<String, Object>)) {
                return out;
            }
            Map<String, Object> context = (Map<String, Object>) parsed;
            Object raw = context.get('allowedFieldTypes');
            if (!(raw instanceof List<Object>)) {
                return out;
            }
            for (Object value : (List<Object>) raw) {
                String normalized = normalizeScoutFieldType(stringValue(value));
                if (String.isNotBlank(normalized) && !out.contains(normalized)) {
                    out.add(normalized);
                }
            }
        } catch (Exception ex) {
            return new List<String>();
        }
        return out;
    }

    private static String normalizeScoutFieldType(String value) {
        String squashed = String.isBlank(value)
            ? ''
            : value.toLowerCase().replaceAll('[^a-z0-9]', '');
        for (String fieldType : SCOUT_FIELD_TYPES) {
            if (fieldType.toLowerCase().replaceAll('[^a-z0-9]', '') == squashed) {
                return fieldType;
            }
        }
        if (squashed == 'boolean') {
            return 'Checkbox';
        }
        if (squashed == 'datetime') {
            return 'DateTime';
        }
        if (squashed == 'masterdetail') {
            return 'MasterDetail';
        }
        return '';
    }

    private static Boolean listContainsOnly(List<String> values, Set<String> allowed) {
        if (values == null || values.isEmpty()) {
            return false;
        }
        for (String value : values) {
            if (!allowed.contains(value)) {
                return false;
            }
        }
        return true;
    }

    private static String buildScoutRowsModeInstruction(
        String mode,
        List<String> allowedTypes
    ) {
        if (allowedTypes != null && !allowedTypes.isEmpty()) {
            if (allowedTypes.size() == 1 && allowedTypes[0] == 'Formula') {
                return 'Generate only Formula field rows. Every row must use type Formula and include formula plus formulaReturnType. Do not return core, Lookup, or MasterDetail fields.';
            }
            if (
                listContainsOnly(
                    allowedTypes,
                    new Set<String>{ 'Lookup', 'MasterDetail' }
                )
            ) {
                return 'Generate only relationship field rows. Every row must use type Lookup or MasterDetail and include referenceTo. Do not return Formula or core fields.';
            }
            if (
                !allowedTypes.contains('Formula') &&
                !allowedTypes.contains('Lookup') &&
                !allowedTypes.contains('MasterDetail')
            ) {
                return 'Generate only core field rows. Do not return Formula, Lookup, or MasterDetail fields. Leave formula, referenceTo, and childRelationshipName blank.';
            }
            return 'Generate only field rows whose type is included in the selected Field Types from context. Include formula and formulaReturnType for Formula rows. Include referenceTo and childRelationshipName when known for Lookup or MasterDetail rows. Leave keys that do not apply blank.';
        }
        if (mode == 'build-formula' || mode == 'formula') {
            return 'Generate only Formula field rows. Every row must use type Formula and include formula plus formulaReturnType. Do not return core, Lookup, or MasterDetail fields.';
        }
        if (mode == 'build-relationship' || mode == 'relationship') {
            return 'Generate only relationship field rows. Every row must use type Lookup or MasterDetail and include referenceTo. Do not return Formula or core fields.';
        }
        if (mode == 'build-core' || mode == 'core') {
            return 'Generate only core field rows. Do not return Formula, Lookup, or MasterDetail fields. Leave formula, referenceTo, and childRelationshipName blank.';
        }
        return 'Generate rows that match the active Field Creator section in the provided context.';
    }

    private static String buildScoutRowsAllowedTypesLine(
        String mode,
        List<String> allowedTypes
    ) {
        if (allowedTypes != null && !allowedTypes.isEmpty()) {
            return 'Use only these types: ' + String.join(allowedTypes, ', ') + '.';
        }
        if (mode == 'build-formula' || mode == 'formula') {
            return 'Use only this type: Formula.';
        }
        if (mode == 'build-relationship' || mode == 'relationship') {
            return 'Use only these types: Lookup, MasterDetail.';
        }
        if (mode == 'build-core' || mode == 'core') {
            return 'Use only these types: Text, Textarea, Number, Percent, Currency, Checkbox, Date, DateTime, Picklist, Multiselect Picklist.';
        }
        return 'Use types: Text, Textarea, Number, Percent, Currency, Checkbox, Date, DateTime, Picklist, Multiselect Picklist, Lookup, MasterDetail, Formula.';
    }

    private static AbsFieldCreatorTypes.ScoutResponse sendScout(String message) {
        return sendScout(
            message,
            new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
        );
    }

    private static AbsFieldCreatorTypes.ScoutResponse sendScout(
        String message,
        List<AbsProjectTemplateCreatorTypes.ScoutFileRequest> files
    ) {
        AbsProjectTemplateCreatorTypes.ScoutResponse scout =
            new AbsProjectTemplateCreatorScoutService().generateTemplate(
                message,
                files == null
                    ? new List<AbsProjectTemplateCreatorTypes.ScoutFileRequest>()
                    : files
            );
        AbsFieldCreatorTypes.ScoutResponse result =
            new AbsFieldCreatorTypes.ScoutResponse();
        result.text = scout.text;
        result.conversationId = scout.conversationId;
        result.traceId = scout.traceId;
        return result;
    }

    private static Boolean isNoiseObject(
        String apiName,
        Schema.DescribeSObjectResult describe
    ) {
        if (String.isBlank(apiName) || describe == null || describe.isDeprecatedAndHidden()) {
            return true;
        }
        String apiLower = apiName.toLowerCase();
        String label = String.isBlank(describe.getLabel()) ? '' : describe.getLabel();
        String labelLower = label.toLowerCase();
        if (labelLower.startsWith('share:')) {
            return true;
        }
        if (apiLower.endsWith('feed') || apiLower.endsWith('history')) {
            return true;
        }
        if (apiLower.endsWith('share') || apiLower.endsWith('tag')) {
            return true;
        }
        if (
            apiLower.endsWith('changeevent') ||
            apiLower.endsWith('eventstream')
        ) {
            return true;
        }
        if (
            apiLower == 'feeditem' ||
            apiLower.endsWith('__mdt') ||
            apiLower.endsWith('__e') ||
            apiLower.endsWith('__b')
        ) {
            return true;
        }
        if (
            !describe.isCustom() &&
            isNonFieldConfigStandardObject(apiLower)
        ) {
            return true;
        }
        return String.isBlank(label) || label.startsWith('__MISSING LABEL__');
    }

    private static Boolean isNonFieldConfigStandardObject(String apiLower) {
        if (NON_FIELD_CONFIG_STANDARD_OBJECTS.contains(apiLower)) {
            return true;
        }
        for (String prefix : NON_FIELD_CONFIG_STANDARD_PREFIXES) {
            if (apiLower.startsWith(prefix)) {
                return true;
            }
        }
        return false;
    }

    private static String extractNamespace(String apiName) {
        if (String.isBlank(apiName)) {
            return '';
        }
        List<String> parts = apiName.split('__');
        if (parts.size() < 3) {
            return '';
        }
        String suffix = parts[parts.size() - 1].toLowerCase();
        if (
            new Set<String>{ 'c', 'mdt', 'e', 'b', 'x' }.contains(suffix) &&
            String.isNotBlank(parts[0])
        ) {
            return parts[0];
        }
        return '';
    }

    private static String toUiFieldType(Schema.DescribeFieldResult fieldDescribe) {
        if (fieldDescribe.isCalculated()) {
            return 'Formula';
        }

        String rawType = String.valueOf(fieldDescribe.getType()).toLowerCase();
        if (rawType == 'textarea') {
            return 'Textarea';
        }
        if (rawType == 'double' || rawType == 'integer' || rawType == 'long') {
            return 'Number';
        }
        if (rawType == 'percent') {
            return 'Percent';
        }
        if (rawType == 'currency') {
            return 'Currency';
        }
        if (rawType == 'boolean') {
            return 'Checkbox';
        }
        if (rawType == 'date') {
            return 'Date';
        }
        if (rawType == 'datetime') {
            return 'DateTime';
        }
        if (rawType == 'picklist') {
            return 'Picklist';
        }
        if (rawType == 'multipicklist') {
            return 'Multiselect Picklist';
        }
        if (rawType == 'reference') {
            return 'Lookup';
        }
        if (rawType == 'url') {
            return 'Url';
        }
        return 'Text';
    }

    private static Map<String, Object> createCustomFieldMetadata(
        AbsFieldCreatorTypes.FieldRow field,
        String objectApiName,
        String referenceTo
    ) {
        String rawType = normalizeFieldTypeValue(firstNonBlank(field.type, 'Text'));
        Boolean isFormula = rawType == 'Formula' || String.isNotBlank(field.formula);
        String metadataType = rawType;
        if (metadataType == 'Textarea') {
            metadataType = 'TextArea';
        } else if (metadataType == 'Multiselect Picklist') {
            metadataType = 'MultiselectPicklist';
        }

        if (isFormula) {
            String returnType = normalizeFormulaReturnType(
                firstNonBlank(field.formulaReturnType, 'Text')
            );
            metadataType = returnType == 'Textarea' ? 'Text' : returnType;
        }

        Decimal parsedLength = field.length;
        Decimal parsedScale = field.scale;

        if (!isFormula && rawType == 'Textarea' && parsedLength != null && parsedLength > 255) {
            metadataType = 'LongTextArea';
        }

        Map<String, Object> metadata = new Map<String, Object>{
            'label' => firstNonBlank(field.label, field.api, ''),
            'type' => metadataType
        };

        if (isFormula) {
            metadata.put('formula', stringValue(field.formula).trim());
            metadata.put('formulaTreatBlanksAs', 'BlankAsBlank');
        }

        if (!isFormula && metadataType == 'Text') {
            metadata.put('length', parsedLength == null ? 255 : parsedLength.intValue());
        } else if (!isFormula && metadataType == 'LongTextArea') {
            metadata.put('length', parsedLength == null ? 32000 : parsedLength.intValue());
            metadata.put('visibleLines', 5);
        }

        if (NUMERIC_TYPES.contains(metadataType)) {
            Integer scale = parsedScale == null ? defaultScale(metadataType) : parsedScale.intValue();
            Integer leftDigits = parsedLength == null ? 18 : parsedLength.intValue();
            Integer precision = Math.min(18, Math.max(1, leftDigits + Math.max(0, scale)));
            metadata.put('precision', precision);
            metadata.put('scale', Math.min(Math.max(0, scale), precision));
        }

        if (!isFormula && (metadataType == 'Picklist' || metadataType == 'MultiselectPicklist')) {
            metadata.put('valueSet', normalizePicklistEntries(field.picklistValues));
            if (metadataType == 'MultiselectPicklist') {
                metadata.put('visibleLines', 10);
            }
        }

        if (!isFormula && metadataType == 'Checkbox') {
            metadata.put('defaultValue', 'false');
        }

        if (!isFormula && (metadataType == 'Lookup' || metadataType == 'MasterDetail')) {
            metadata.put('referenceTo', referenceTo);
            metadata.put(
                'relationshipName',
                firstNonBlank(
                    field.childRelationshipName,
                    makeChildRelationshipName(objectApiName, field.label, field.api)
                )
            );
            metadata.put('relationshipLabel', firstNonBlank(field.label, field.api, ''));
            if (metadataType == 'Lookup') {
                metadata.put('deleteConstraint', 'SetNull');
            } else {
                metadata.put('relationshipOrder', 0);
            }
        }

        if (!isFormula && metadataType != 'MasterDetail' && field.required == true) {
            metadata.put('required', true);
        }
        if (
            !isFormula &&
            metadataType != 'Lookup' &&
            metadataType != 'MasterDetail' &&
            field.unique == true
        ) {
            metadata.put('unique', true);
        }
        if (
            !isFormula &&
            metadataType != 'Lookup' &&
            metadataType != 'MasterDetail' &&
            field.externalId == true
        ) {
            metadata.put('externalId', true);
        }

        if (String.isNotBlank(field.helpText)) {
            metadata.put('inlineHelpText', field.helpText);
        }
        if (String.isNotBlank(field.description)) {
            metadata.put('description', field.description);
        }

        return metadata;
    }

    private static Integer defaultScale(String metadataType) {
        if (metadataType == 'Number' || metadataType == 'Currency') {
            return 2;
        }
        return 0;
    }

    private static String buildCustomFieldMetadataXml(
        String fullName,
        Map<String, Object> metadata
    ) {
        List<String> parts = new List<String>{
            '<met:fullName>' + escapeXml(fullName) + '</met:fullName>'
        };

        appendTag(parts, 'defaultValue', metadata.get('defaultValue'));
        appendTag(parts, 'deleteConstraint', metadata.get('deleteConstraint'));
        appendTag(parts, 'description', metadata.get('description'));
        appendBoolTag(parts, 'externalId', metadata);
        appendTag(parts, 'formula', metadata.get('formula'));
        appendTag(parts, 'formulaTreatBlanksAs', metadata.get('formulaTreatBlanksAs'));
        appendTag(parts, 'inlineHelpText', metadata.get('inlineHelpText'));
        appendTag(parts, 'label', metadata.get('label'));
        appendTag(parts, 'length', metadata.get('length'));
        appendTag(parts, 'precision', metadata.get('precision'));
        appendTag(parts, 'referenceTo', metadata.get('referenceTo'));
        appendTag(parts, 'relationshipLabel', metadata.get('relationshipLabel'));
        appendTag(parts, 'relationshipName', metadata.get('relationshipName'));
        appendTag(parts, 'relationshipOrder', metadata.get('relationshipOrder'));
        appendBoolTag(parts, 'required', metadata);
        appendTag(parts, 'scale', metadata.get('scale'));
        appendTag(parts, 'type', metadata.get('type'));
        appendBoolTag(parts, 'unique', metadata);

        if (metadata.containsKey('valueSet')) {
            parts.add(buildValueSetXml((List<String>) metadata.get('valueSet')));
        }

        appendTag(parts, 'visibleLines', metadata.get('visibleLines'));
        return String.join(parts, '');
    }

    private static void appendTag(List<String> parts, String tag, Object value) {
        if (value == null) {
            return;
        }
        String text = String.valueOf(value).trim();
        if (String.isBlank(text)) {
            return;
        }
        parts.add('<met:' + tag + '>' + escapeXml(text) + '</met:' + tag + '>');
    }

    private static void appendBoolTag(
        List<String> parts,
        String tag,
        Map<String, Object> metadata
    ) {
        if (!metadata.containsKey(tag)) {
            return;
        }
        parts.add(
            '<met:' + tag + '>' + (((Boolean) metadata.get(tag)) ? 'true' : 'false') + '</met:' + tag + '>'
        );
    }

    private static String buildValueSetXml(List<String> values) {
        List<String> entries = new List<String>();
        for (String value : values == null ? new List<String>() : values) {
            String text = value == null ? '' : value.trim();
            if (String.isBlank(text)) {
                continue;
            }
            entries.add(
                '<met:value>' +
                '<met:fullName>' +
                escapeXml(text) +
                '</met:fullName>' +
                '<met:default>false</met:default>' +
                '<met:label>' +
                escapeXml(text) +
                '</met:label>' +
                '</met:value>'
            );
        }
        if (entries.isEmpty()) {
            return '';
        }
        return '<met:valueSet><met:valueSetDefinition>' +
            String.join(entries, '') +
            '<met:sorted>false</met:sorted>' +
            '</met:valueSetDefinition></met:valueSet>';
    }

    private static AbsFieldCreatorTypes.CreateFieldResult buildCreateSuccessResult(
        String objectApiName,
        String fieldApi,
        String fullName,
        Boolean exists,
        String resultId,
        String message
    ) {
        Map<String, String> fieldInfo = findCustomFieldInfo(objectApiName, fieldApi, fullName);
        String fieldId = firstNonBlank(fieldInfo.get('fieldId'), resultId, '');
        String entityId = fieldInfo.get('entityId');

        AbsFieldCreatorTypes.CreateFieldResult result =
            new AbsFieldCreatorTypes.CreateFieldResult();
        result.success = true;
        result.exists = exists;
        result.id = fieldId;
        result.fullName = fullName;
        result.message = message;
        result.setupUrl = buildFieldSetupUrl(
            firstNonBlank(to15(entityId), objectApiName),
            to15(fieldId)
        );
        if (String.isBlank(result.setupUrl)) {
            result.setupUrl = buildObjectFieldsSetupUrl(objectApiName);
        }
        return result;
    }

    private static AbsFieldCreatorTypes.CreateFieldResult buildDuplicateResult(
        String objectApiName,
        String fieldApi,
        String fullName,
        String message
    ) {
        Map<String, String> fieldInfo = findCustomFieldInfo(objectApiName, fieldApi, fullName);
        if (String.isBlank(fieldInfo.get('fieldId')) && !fieldExists(fullName)) {
            AbsFieldCreatorTypes.CreateFieldResult result =
                new AbsFieldCreatorTypes.CreateFieldResult();
            result.success = false;
            result.fullName = fullName;
            result.error = message;
            return result;
        }
        return buildCreateSuccessResult(objectApiName, fieldApi, fullName, true, '', message);
    }

    private static Map<String, String> findCustomFieldInfo(
        String objectApiName,
        String fieldApi,
        String fullName
    ) {
        Map<String, String> out = new Map<String, String>{
            'fieldId' => '',
            'entityId' => ''
        };

        try {
            String fieldDefinitionQuery =
                'SELECT DurableId FROM FieldDefinition WHERE EntityDefinition.QualifiedApiName = \'' +
                escapeSoql(objectApiName) +
                '\' AND QualifiedApiName = \'' +
                escapeSoql(fieldApi) +
                '\' LIMIT 1';
            List<Object> fieldDefinitions = toolingQuery(fieldDefinitionQuery);
            if (!fieldDefinitions.isEmpty()) {
                Map<String, Object> row = (Map<String, Object>) fieldDefinitions[0];
                String fieldId = extractFieldIdFromDurableId(
                    stringValue(row.get('DurableId'))
                );
                if (String.isNotBlank(fieldId)) {
                    out.put('fieldId', fieldId);
                    out.put('entityId', objectApiName);
                    return out;
                }
            }
        } catch (Exception ex) {
            // Fall back to CustomField lookup below.
        }

        try {
            String developerName = customFieldDeveloperName(fieldApi);
            String query =
                'SELECT Id, EntityDefinitionId, TableEnumOrId FROM CustomField WHERE DeveloperName = \'' +
                escapeSoql(developerName) +
                '\' LIMIT 100';
            List<Object> records = toolingQuery(query);
            Map<String, Object> fallbackRow;
            for (Object record : records) {
                Map<String, Object> row = (Map<String, Object>) record;
                if (fallbackRow == null) {
                    fallbackRow = row;
                }
                if (
                    objectApiName == stringValue(row.get('TableEnumOrId')) ||
                    objectApiName == stringValue(row.get('EntityDefinitionId'))
                ) {
                    return customFieldInfoFromRow(row, objectApiName);
                }
            }
            if (records.size() == 1 && fallbackRow != null) {
                return customFieldInfoFromRow(fallbackRow, objectApiName);
            }
        } catch (Exception ex) {
            return out;
        }
        return out;
    }

    private static Map<String, String> customFieldInfoFromRow(
        Map<String, Object> row,
        String objectApiName
    ) {
        return new Map<String, String>{
            'fieldId' => stringValue(row.get('Id')),
            'entityId' => firstNonBlank(
                stringValue(row.get('EntityDefinitionId')),
                firstNonBlank(stringValue(row.get('TableEnumOrId')), objectApiName)
            )
        };
    }

    private static String customFieldDeveloperName(String fieldApi) {
        String text = stringValue(fieldApi).trim();
        return text.endsWith('__c') ? text.substring(0, text.length() - 3) : text;
    }

    private static String extractFieldIdFromDurableId(String durableId) {
        String text = stringValue(durableId).trim();
        if (String.isBlank(text) || !text.contains('.')) {
            return '';
        }
        String candidate = text.substring(text.lastIndexOf('.') + 1);
        return candidate.startsWith('00N') ? candidate : '';
    }

    private static List<Object> toolingQuery(String soql) {
        String sessionId = getSessionId();
        HttpRequest request = new HttpRequest();
        request.setEndpoint(
            getOrgBaseUrl() +
            '/services/data/v' +
            API_VERSION +
            '/tooling/query?q=' +
            EncodingUtil.urlEncode(soql, 'UTF-8')
        );
        request.setMethod('GET');
        request.setTimeout(CALLOUT_TIMEOUT_MS);
        request.setHeader('Accept', 'application/json');
        request.setHeader('Authorization', 'Bearer ' + sessionId);

        HttpResponse response = new Http().send(request);
        if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
            throw new FieldCreatorException('Tooling API failed: ' + response.getBody());
        }
        Map<String, Object> payload =
            (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
        return (List<Object>) payload.get('records');
    }

    private static String sendMetadataSoap(String action, String innerXml) {
        String sessionId = getSessionId();
        String envelope =
            '<?xml version="1.0" encoding="utf-8"?>' +
            '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:met="http://soap.sforce.com/2006/04/metadata">' +
            '<soapenv:Header>' +
            '<met:SessionHeader><met:sessionId>' +
            escapeXml(sessionId) +
            '</met:sessionId></met:SessionHeader>' +
            '</soapenv:Header>' +
            '<soapenv:Body>' +
            innerXml +
            '</soapenv:Body>' +
            '</soapenv:Envelope>';

        HttpRequest request = new HttpRequest();
        request.setEndpoint(getOrgBaseUrl() + '/services/Soap/m/' + API_VERSION);
        request.setMethod('POST');
        request.setTimeout(CALLOUT_TIMEOUT_MS);
        request.setHeader('Content-Type', 'text/xml; charset=utf-8');
        request.setHeader('SOAPAction', action);
        request.setHeader('Accept', 'text/xml');
        request.setBody(envelope);

        HttpResponse response = new Http().send(request);
        String body = response.getBody();
        String fault = parseSoapFault(body);
        if (String.isNotBlank(fault)) {
            throw new FieldCreatorException(fault);
        }
        if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
            throw new FieldCreatorException(
                'Metadata API failed: HTTP ' +
                response.getStatusCode() +
                ' ' +
                summarizeDebugText(body, 2000)
            );
        }
        return body;
    }

    private static String summarizeDebugText(String value, Integer maxLength) {
        String text = String.valueOf(value).replaceAll('\\s+', ' ').trim();
        Integer limitSize = maxLength == null || maxLength <= 0 ? 1000 : maxLength;
        return text.length() > limitSize
            ? text.substring(0, limitSize) + '...'
            : text;
    }

    private static List<Map<String, String>> parseMetadataResults(String xml) {
        List<Map<String, String>> out = new List<Map<String, String>>();
        Matcher matcher = Pattern.compile(
                '(?is)<(?:\\w+:)?result\\b[^>]*>(.*?)</(?:\\w+:)?result>'
            )
            .matcher(String.valueOf(xml));
        while (matcher.find()) {
            String block = matcher.group(0);
            out.add(
                new Map<String, String>{
                    'success' => extractTagValue(block, 'success'),
                    'statusCode' => extractTagValue(block, 'statusCode'),
                    'message' => extractTagValue(block, 'message'),
                    'fullName' => extractTagValue(block, 'fullName'),
                    'id' => extractTagValue(block, 'id')
                }
            );
        }
        return out;
    }

    private static String parseSoapFault(String xml) {
        if (String.isBlank(xml) || !Pattern.compile('(?is)<(?:\\w+:)?Fault\\b').matcher(xml).find()) {
            return '';
        }
        return firstNonBlank(
            extractTagValue(xml, 'faultstring'),
            extractTagValue(xml, 'message'),
            'Metadata API fault'
        );
    }

    private static String extractTagValue(String xml, String tag) {
        if (String.isBlank(xml) || String.isBlank(tag)) {
            return '';
        }
        Matcher matcher = Pattern.compile(
                '(?is)<(?:\\w+:)?' +
                tag +
                '\\b[^>]*>(.*?)</(?:\\w+:)?' +
                tag +
                '>'
            )
            .matcher(xml);
        if (!matcher.find()) {
            return '';
        }
        return unescapeXml(matcher.group(1)).trim();
    }

    private static String getSessionId() {
        String sessionId = String.isBlank(sessionIdOverride)
            ? UserInfo.getSessionId()
            : sessionIdOverride;
        if (String.isBlank(sessionId)) {
            throw new FieldCreatorException(
                'No Salesforce session is available for Metadata API calls.'
            );
        }
        return sessionId;
    }

    private static String getOrgBaseUrl() {
        return String.isBlank(orgBaseUrlOverride)
            ? System.URL.getOrgDomainUrl().toExternalForm().replaceAll('/+$', '')
            : orgBaseUrlOverride.replaceAll('/+$', '');
    }

    private static String buildFieldSetupUrl(String objectKey, String fieldId) {
        if (String.isBlank(objectKey) || String.isBlank(fieldId)) {
            return '';
        }
        return getOrgBaseUrl() +
            '/lightning/setup/ObjectManager/' +
            EncodingUtil.urlEncode(objectKey, 'UTF-8') +
            '/FieldsAndRelationships/' +
            EncodingUtil.urlEncode(fieldId, 'UTF-8') +
            '/view';
    }

    private static String buildObjectFieldsSetupUrl(String objectApiName) {
        if (String.isBlank(objectApiName)) {
            return '';
        }
        return getOrgBaseUrl() +
            '/lightning/setup/ObjectManager/' +
            EncodingUtil.urlEncode(objectApiName, 'UTF-8') +
            '/FieldsAndRelationships/view';
    }

    private static String resolveReferenceToApiName(String candidate) {
        String raw = candidate == null ? '' : candidate.trim();
        if (String.isBlank(raw)) {
            return '';
        }
        if (
            Pattern.compile('(?i)^[A-Za-z][A-Za-z0-9_]*(__(c|x|mdt|e|b))?$')
                .matcher(raw)
                .matches()
        ) {
            return raw;
        }

        String normalized = raw.toLowerCase();
        for (String apiName : Schema.getGlobalDescribe().keySet()) {
            Schema.DescribeSObjectResult describe =
                Schema.getGlobalDescribe().get(apiName).getDescribe();
            if (
                apiName.toLowerCase() == normalized ||
                (!String.isBlank(describe.getLabel()) &&
                describe.getLabel().toLowerCase() == normalized)
            ) {
                return apiName;
            }
        }
        return raw;
    }

    private static String makeChildRelationshipName(
        String objectApi,
        String label,
        String api
    ) {
        String objectPart = firstNonBlank(objectApi, 'Related').replace('__c', '');
        if (!objectPart.endsWith('s')) {
            objectPart += 's';
        }
        String fieldPart = firstNonBlank(label, api, 'Lookup')
            .replace('__c', '')
            .replaceAll('[^A-Za-z0-9_]+', '_')
            .replaceAll('_+', '_')
            .replaceAll('^_+|_+$', '');
        String value = (objectPart + '_' + fieldPart)
            .replaceAll('[^A-Za-z0-9_]+', '_')
            .replaceAll('_+', '_')
            .replaceAll('^_+|_+$', '');
        if (String.isBlank(value)) {
            value = 'RelatedRecords';
        }
        if (!Pattern.compile('^[A-Za-z].*').matcher(value).matches()) {
            value = 'R' + value;
        }
        return value.length() > 40 ? value.substring(0, 40) : value;
    }

    private static String normalizeFieldTypeValue(String value) {
        String raw = firstNonBlank(value, 'Text').trim();
        String squashed = raw.toLowerCase().replaceAll('[^a-z0-9]+', '');
        if (squashed == 'textarea') {
            return 'Textarea';
        }
        if (squashed == 'datetime') {
            return 'DateTime';
        }
        if (squashed == 'multiselectpicklist') {
            return 'Multiselect Picklist';
        }
        if (squashed == 'masterdetail') {
            return 'MasterDetail';
        }
        if (squashed == 'url') {
            return 'Url';
        }
        if (squashed == 'boolean') {
            return 'Checkbox';
        }
        return raw;
    }

    private static String normalizeFormulaReturnType(String value) {
        String raw = firstNonBlank(value, 'Text').trim();
        String squashed = raw.toLowerCase().replaceAll('[^a-z0-9]+', '');
        if (
            squashed == 'text' ||
            squashed == 'string' ||
            squashed == 'textarea' ||
            squashed == 'longtextarea' ||
            squashed == 'richtextarea'
        ) {
            return 'Text';
        }
        if (
            squashed == 'number' ||
            squashed == 'double' ||
            squashed == 'decimal' ||
            squashed == 'int' ||
            squashed == 'integer' ||
            squashed == 'long'
        ) {
            return 'Number';
        }
        if (squashed == 'currency') {
            return 'Currency';
        }
        if (squashed == 'percent') {
            return 'Percent';
        }
        if (squashed == 'checkbox' || squashed == 'boolean') {
            return 'Checkbox';
        }
        if (squashed == 'date') {
            return 'Date';
        }
        if (squashed == 'datetime') {
            return 'DateTime';
        }
        return raw;
    }

    private static List<String> normalizePicklistEntries(String input) {
        List<String> out = new List<String>();
        Set<String> seen = new Set<String>();
        String normalized = stringValue(input)
            .replace('\r\n', '\n')
            .replace('\r', '\n')
            .replace(';', ',')
            .replace('|', ',')
            .replace('\n', ',');
        for (String part : normalized.split(',')) {
            String value = part == null ? '' : part.trim();
            if (String.isBlank(value) || seen.contains(value)) {
                continue;
            }
            seen.add(value);
            out.add(value);
        }
        return out;
    }

    private static List<String> uniqueStrings(List<String> values) {
        List<String> out = new List<String>();
        Set<String> seen = new Set<String>();
        if (values == null) {
            return out;
        }
        for (String value : values) {
            String text = value == null ? '' : value.trim();
            if (String.isBlank(text) || seen.contains(text)) {
                continue;
            }
            seen.add(text);
            out.add(text);
        }
        return out;
    }

    private static Boolean fieldExists(String fullName) {
        Integer dotIndex = String.isBlank(fullName) ? -1 : fullName.lastIndexOf('.');
        if (dotIndex <= 0 || dotIndex >= fullName.length() - 1) {
            return false;
        }
        String objectApi = fullName.substring(0, dotIndex);
        String fieldApi = fullName.substring(dotIndex + 1);
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApi);
        return objectType != null && objectType.getDescribe().fields.getMap().containsKey(fieldApi);
    }

    private static String joinDmlErrors(String prefix, Database.Error[] errors) {
        List<String> parts = new List<String>();
        for (Database.Error error : errors) {
            parts.add(error.getMessage());
        }
        return prefix + ': ' + String.join(parts, '; ');
    }

    private static Boolean allErrorsAreLicenseSObjectTypeErrors(
        Database.Error[] errors
    ) {
        if (errors == null || errors.isEmpty()) {
            return false;
        }
        for (Database.Error error : errors) {
            if (!isLicenseSObjectTypeErrorMessage(error.getMessage())) {
                return false;
            }
        }
        return true;
    }

    @TestVisible
    private static Boolean isLicenseSObjectTypeErrorMessage(String message) {
        String text = String.valueOf(message).toLowerCase();
        return text.contains('user license') && text.contains('sobjecttype');
    }

    private static Map<String, String> accessTargetLabelsForParents(
        List<String> parentIds
    ) {
        Map<String, String> out = new Map<String, String>();
        if (parentIds == null || parentIds.isEmpty()) {
            return out;
        }
        for (PermissionSet row : [
            SELECT Id, IsOwnedByProfile, ProfileId
            FROM PermissionSet
            WHERE Id IN :parentIds
        ]) {
            out.put(
                String.valueOf(row.Id),
                row.IsOwnedByProfile || row.ProfileId != null
                    ? 'profile'
                    : 'permission set'
            );
        }
        return out;
    }

    @TestVisible
    private static void addLicenseWarning(
        AbsFieldCreatorTypes.FieldPermissionResult result,
        String sObjectType,
        String accessTargetLabel
    ) {
        String objectLabel = String.isBlank(sObjectType) ? 'the object' : sObjectType;
        String targetLabel = String.isBlank(accessTargetLabel)
            ? 'access'
            : accessTargetLabel.toLowerCase() + ' access';
        String warning =
            'Skipped one or more ' +
            targetLabel +
            ' rows for ' +
            objectLabel +
            ' because the assigned user license does not allow that object.';
        if (!result.warnings.contains(warning)) {
            result.warnings.add(warning);
        }
    }

    private static String normalizeRequired(String value, String message) {
        String normalized = value == null ? '' : value.trim();
        if (String.isBlank(normalized)) {
            throw new FieldCreatorException(message);
        }
        return normalized;
    }

    private static Boolean looksDuplicate(String message) {
        String text = String.valueOf(message).toLowerCase();
        return text.contains('already a field named') || text.contains('duplicate');
    }

    private static String escapeSoql(String value) {
        return String.escapeSingleQuotes(String.valueOf(value));
    }

    private static String escapeXml(Object value) {
        return String.valueOf(value)
            .replace('&', '&amp;')
            .replace('<', '&lt;')
            .replace('>', '&gt;')
            .replace('"', '&quot;')
            .replace('\'', '&apos;');
    }

    private static String unescapeXml(String value) {
        return String.valueOf(value)
            .replace('&lt;', '<')
            .replace('&gt;', '>')
            .replace('&quot;', '"')
            .replace('&apos;', '\'')
            .replace('&amp;', '&');
    }

    private static String to15(String value) {
        String text = value == null ? '' : value.trim();
        return text.length() > 15 ? text.substring(0, 15) : text;
    }

    private static String stringValue(Object value) {
        return value == null ? '' : String.valueOf(value);
    }

    private static String firstNonBlank(String a, String b) {
        return String.isBlank(a) ? b : a;
    }

    private static String firstNonBlank(String a, String b, String c) {
        if (String.isNotBlank(a)) {
            return a;
        }
        if (String.isNotBlank(b)) {
            return b;
        }
        return c;
    }

    private static String firstNonBlank(String a, String b, String c, String d) {
        String first = firstNonBlank(a, b, c);
        return String.isBlank(first) ? d : first;
    }
}