public without sharing class ProjectResourceRoleActTriggerHandler {
	public static void beforeSave(List<sitetracker__st_Activity__c> records, Map<Id, sitetracker__st_Activity__c> oldMap) {
		ProjectResourceRoleService.beforeActivitySave(records, oldMap);
	}
}