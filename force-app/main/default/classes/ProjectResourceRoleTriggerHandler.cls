public without sharing class ProjectResourceRoleTriggerHandler {
	public static void beforeSave(List<Project_Resource_Role__c> records) {
		ProjectResourceRoleService.beforeProjectResourceRoleSave(records);
	}

	public static void afterChange(List<Project_Resource_Role__c> records) {
		Set<Id> projectIds = new Set<Id>();
		for (Project_Resource_Role__c record : records) {
			if (record.Project__c != null) {
				projectIds.add(record.Project__c);
			}
		}
		ProjectResourceRoleService.refreshActivitiesForProjects(projectIds);
	}
}