public class AbsFieldCreatorTypes {
    public class ObjectOption implements Comparable {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
        @AuraEnabled public String keyPrefix;
        @AuraEnabled public String namespace;
        @AuraEnabled public Boolean custom = false;
        @AuraEnabled public Boolean createable = false;
        @AuraEnabled public Boolean updateable = false;
        @AuraEnabled public Boolean deletable = false;

        public Integer compareTo(Object other) {
            ObjectOption right = (ObjectOption) other;
            String leftLabel = label == null ? '' : label.toLowerCase();
            String rightLabel = right == null || right.label == null
                ? ''
                : right.label.toLowerCase();
            Integer labelCompare = leftLabel.compareTo(rightLabel);
            if (labelCompare != 0) {
                return labelCompare;
            }
            String leftApi = apiName == null ? '' : apiName.toLowerCase();
            String rightApi = right == null || right.apiName == null
                ? ''
                : right.apiName.toLowerCase();
            return leftApi.compareTo(rightApi);
        }
    }

    public class FieldInfo implements Comparable {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
        @AuraEnabled public String type;
        @AuraEnabled public Boolean custom = false;
        @AuraEnabled public Boolean calculated = false;
        @AuraEnabled public Boolean createable = false;
        @AuraEnabled public Boolean updateable = false;
        @AuraEnabled public Boolean nillable = false;
        @AuraEnabled public Integer length;
        @AuraEnabled public Integer precision;
        @AuraEnabled public Integer scale;
        @AuraEnabled public String inlineHelpText;
        @AuraEnabled public String description;
        @AuraEnabled public String relationshipName;
        @AuraEnabled public List<String> referenceTo = new List<String>();
        @AuraEnabled public List<String> picklistValues = new List<String>();

        public Integer compareTo(Object other) {
            FieldInfo right = (FieldInfo) other;
            String leftLabel = label == null ? '' : label.toLowerCase();
            String rightLabel = right == null || right.label == null
                ? ''
                : right.label.toLowerCase();
            Integer labelCompare = leftLabel.compareTo(rightLabel);
            if (labelCompare != 0) {
                return labelCompare;
            }
            String leftApi = apiName == null ? '' : apiName.toLowerCase();
            String rightApi = right == null || right.apiName == null
                ? ''
                : right.apiName.toLowerCase();
            return leftApi.compareTo(rightApi);
        }
    }

    public class DescribeResult {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
        @AuraEnabled public List<FieldInfo> fields = new List<FieldInfo>();
    }

    public class GrantTarget implements Comparable {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String label;
        @AuraEnabled public Boolean isOwnedByProfile = false;
        @AuraEnabled public String profileId;
        @AuraEnabled public String profileName;
        @AuraEnabled public Boolean isCustom = false;
        @AuraEnabled public String namespacePrefix;
        @AuraEnabled public String licenseName;
        @AuraEnabled public Boolean objectEligibilityRequired = false;
        @AuraEnabled public List<String> eligibleObjectApiNames = new List<String>();

        public Integer compareTo(Object other) {
            GrantTarget right = (GrantTarget) other;
            String leftLabel = label == null ? '' : label.toLowerCase();
            String rightLabel = right == null || right.label == null
                ? ''
                : right.label.toLowerCase();
            Integer labelCompare = leftLabel.compareTo(rightLabel);
            if (labelCompare != 0) {
                return labelCompare;
            }
            String leftName = name == null ? '' : name.toLowerCase();
            String rightName = right == null || right.name == null
                ? ''
                : right.name.toLowerCase();
            return leftName.compareTo(rightName);
        }
    }

    public class GrantTargetsResult {
        @AuraEnabled public List<GrantTarget> permissionSets = new List<GrantTarget>();
        @AuraEnabled public List<GrantTarget> profiles = new List<GrantTarget>();
    }

    public class FieldRow {
        @AuraEnabled public String objectApi;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public String label;
        @AuraEnabled public String api;
        @AuraEnabled public String type;
        @AuraEnabled public Decimal length;
        @AuraEnabled public Decimal scale;
        @AuraEnabled public String picklistValues;
        @AuraEnabled public String referenceTo;
        @AuraEnabled public String childRelationshipName;
        @AuraEnabled public String helpText;
        @AuraEnabled public String description;
        @AuraEnabled public String formula;
        @AuraEnabled public String formulaReturnType;
        @AuraEnabled public Boolean required = false;
        @AuraEnabled public Boolean unique = false;
        @AuraEnabled public Boolean externalId = false;
    }

    public class CreateFieldRequest {
        @AuraEnabled public String objectApiName;
        @AuraEnabled public FieldRow field;
    }

    public class CreateFieldResult {
        @AuraEnabled public Boolean success = false;
        @AuraEnabled public Boolean exists = false;
        @AuraEnabled public String id;
        @AuraEnabled public String fullName;
        @AuraEnabled public String setupUrl;
        @AuraEnabled public String message;
        @AuraEnabled public String error;
        @AuraEnabled public String debug;
    }

    public class DeleteFieldsResult {
        @AuraEnabled public Boolean success = false;
        @AuraEnabled public List<String> deleted = new List<String>();
        @AuraEnabled public List<String> errors = new List<String>();
        @AuraEnabled public String message;
    }

    public class FieldPermissionRequest {
        @AuraEnabled public List<String> parentIds = new List<String>();
        @AuraEnabled public List<String> fields = new List<String>();
        @AuraEnabled public Boolean permissionsRead = false;
        @AuraEnabled public Boolean permissionsEdit = false;
    }

    public class FieldPermissionResult {
        @AuraEnabled public Boolean success = false;
        @AuraEnabled public Integer created = 0;
        @AuraEnabled public Integer updated = 0;
        @AuraEnabled public Integer skipped = 0;
        @AuraEnabled public List<String> warnings = new List<String>();
        @AuraEnabled public List<String> errors = new List<String>();
        @AuraEnabled public String error;
    }

    public class FieldPermissionStatus {
        @AuraEnabled public String parentId;
        @AuraEnabled public String field;
        @AuraEnabled public Boolean permissionsRead = false;
        @AuraEnabled public Boolean permissionsEdit = false;
    }

    public class ExistingFieldResult {
        @AuraEnabled public String fullName;
        @AuraEnabled public Boolean exists = false;
    }

    public class ScoutResponse {
        @AuraEnabled public String text;
        @AuraEnabled public String conversationId;
        @AuraEnabled public String traceId;
    }

    public class ScoutAccessStatus {
        @AuraEnabled public Boolean enabled = false;
        @AuraEnabled public String label;
        @AuraEnabled public String detail;
        @AuraEnabled public String namedCredentialName;
        @AuraEnabled public String agentId;
        @AuraEnabled public String model;
    }
}