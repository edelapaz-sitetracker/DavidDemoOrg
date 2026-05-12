public without sharing class ProjectResourceRoleService {
	public static final String RESOURCE_OWNER_LOOKUP_FIELD_API = 'Activity_Owner_Resource__c';
	public static final String RESOURCE_OWNER_DISPLAY_FIELD_API = 'Activity_Owner_Resource_Display__c';
	public static final String RESOURCE_OWNER_FORMULA_FIELD_API = 'Activity_Owner_Resource_Name__c';
	public static final String RESOURCE_OWNER_FIELD_API = 'Activity_Owner_Resource_Display__c';
	public static final String RESOURCE_OWNER_LABEL = 'Resource';
	private static final String RESOURCE_TYPE_PERSON = 'Person';

	@TestVisible
	private static Boolean isApplyingRoleResolution = false;

	public class ResourceRoleException extends Exception {
	}

	private class ResourceAssignment {
		Id resourceId;
		String resourceName;

		ResourceAssignment(Id resourceId, String resourceName) {
			this.resourceId = resourceId;
			this.resourceName = resourceName;
		}
	}

	public static String normalizeRole(String role) {
		return String.isBlank(role) ? null : role.trim().toLowerCase();
	}

	public static String buildProjectRoleKey(Id projectId, String role) {
		String normalizedRole = normalizeRole(role);
		if (projectId == null || String.isBlank(normalizedRole)) {
			return null;
		}
		return String.valueOf(projectId) + ':' + normalizedRole;
	}

	public static void beforeProjectResourceRoleSave(List<Project_Resource_Role__c> records) {
		if (records == null || records.isEmpty()) {
			return;
		}

		Set<Id> resourceIds = new Set<Id>();
		Set<String> projectRoleKeys = new Set<String>();
		Map<String, Integer> firstIndexByKey = new Map<String, Integer>();
		Set<String> duplicateKeysInTrigger = new Set<String>();

		for (Integer i = 0; i < records.size(); i++) {
			Project_Resource_Role__c record = records[i];
			if (String.isNotBlank(record.Role__c)) {
				record.Role__c = record.Role__c.trim();
			}
			record.Project_Role_Key__c = buildProjectRoleKey(record.Project__c, record.Role__c);

			if (record.Project__c == null || String.isBlank(record.Role__c) || record.Resource__c == null) {
				record.addError('Project, Role, and Resource are required.');
				continue;
			}
			resourceIds.add(record.Resource__c);
			projectRoleKeys.add(record.Project_Role_Key__c);

			if (firstIndexByKey.containsKey(record.Project_Role_Key__c)) {
				duplicateKeysInTrigger.add(record.Project_Role_Key__c);
				records[firstIndexByKey.get(record.Project_Role_Key__c)].addError(
					'Only one Resource can be assigned to a Project role.'
				);
				record.addError('Only one Resource can be assigned to a Project role.');
			} else {
				firstIndexByKey.put(record.Project_Role_Key__c, i);
			}
		}

		validateResources(records, resourceIds);
		validateExistingProjectRoles(records, projectRoleKeys, duplicateKeysInTrigger);
	}

	private static void validateResources(List<Project_Resource_Role__c> records, Set<Id> resourceIds) {
		if (resourceIds.isEmpty()) {
			return;
		}

		Map<Id, sitetracker__Timesheet_User__c> resourcesById = new Map<Id, sitetracker__Timesheet_User__c>(
			[
				SELECT Id, sitetracker__Type__c, sitetracker__Active__c
				FROM sitetracker__Timesheet_User__c
				WHERE Id IN :resourceIds
			]
		);

		for (Project_Resource_Role__c record : records) {
			if (record.Resource__c == null) {
				continue;
			}
			sitetracker__Timesheet_User__c resource = resourcesById.get(record.Resource__c);
			if (resource == null || resource.sitetracker__Type__c != RESOURCE_TYPE_PERSON || resource.sitetracker__Active__c != true) {
				record.addError('Project Resources require an active Person Resource.');
			}
		}
	}

	private static void validateExistingProjectRoles(
		List<Project_Resource_Role__c> records,
		Set<String> projectRoleKeys,
		Set<String> duplicateKeysInTrigger
	) {
		if (projectRoleKeys.isEmpty()) {
			return;
		}

		Map<String, Project_Resource_Role__c> existingByKey = new Map<String, Project_Resource_Role__c>();
		for (Project_Resource_Role__c existingRole : [
			SELECT Id, Project_Role_Key__c
			FROM Project_Resource_Role__c
			WHERE Project_Role_Key__c IN :projectRoleKeys
		]) {
			existingByKey.put(existingRole.Project_Role_Key__c, existingRole);
		}

		for (Project_Resource_Role__c record : records) {
			if (String.isBlank(record.Project_Role_Key__c) || duplicateKeysInTrigger.contains(record.Project_Role_Key__c)) {
				continue;
			}
			Project_Resource_Role__c existingRole = existingByKey.get(record.Project_Role_Key__c);
			if (existingRole != null && existingRole.Id != record.Id) {
				record.addError('Only one Resource can be assigned to a Project role.');
			}
		}
	}

	public static void beforeActivitySave(List<sitetracker__st_Activity__c> newActivities, Map<Id, sitetracker__st_Activity__c> oldMap) {
		if (newActivities == null || newActivities.isEmpty() || isApplyingRoleResolution) {
			return;
		}

		Set<Id> projectIds = new Set<Id>();
		Set<Id> templateIds = new Set<Id>();
		Set<Id> directlySelectedResourceIds = new Set<Id>();
		Set<String> editedResourceNames = new Set<String>();
		for (sitetracker__st_Activity__c activity : newActivities) {
			if (activity.sitetracker__st_Project__c != null) {
				projectIds.add(activity.sitetracker__st_Project__c);
			}
			if (activity.sitetracker__st_Activity_Template__c != null) {
				templateIds.add(activity.sitetracker__st_Activity_Template__c);
			}

			sitetracker__st_Activity__c oldActivity = oldMap == null ? null : oldMap.get(activity.Id);
			if (
				oldActivity != null &&
				activity.Activity_Owner_Resource__c != oldActivity.Activity_Owner_Resource__c &&
				activity.Activity_Owner_Resource__c != null
			) {
				directlySelectedResourceIds.add(activity.Activity_Owner_Resource__c);
			}
			if (
				(oldActivity == null && String.isNotBlank(activity.Activity_Owner_Resource_Display__c)) ||
				(oldActivity != null && hasTextChanged(activity.Activity_Owner_Resource_Display__c, oldActivity.Activity_Owner_Resource_Display__c))
			) {
				String editedResourceName = normalizeResourceName(activity.Activity_Owner_Resource_Display__c);
				if (editedResourceName != null) {
					editedResourceNames.add(editedResourceName);
				}
			}
		}

		Map<Id, String> ownerRoleByTemplateId = getOwnerRoleByTemplateId(templateIds);
		Map<Id, Map<String, ResourceAssignment>> resourcesByProjectRole = getResourcesByProjectRole(projectIds);
		Map<Id, ResourceAssignment> resourcesById = getResourcesById(directlySelectedResourceIds);
		Map<String, List<ResourceAssignment>> resourcesByName = getResourcesByName(editedResourceNames);

		for (sitetracker__st_Activity__c activity : newActivities) {
			sitetracker__st_Activity__c oldActivity = oldMap == null ? null : oldMap.get(activity.Id);
			if (oldActivity != null && activity.Activity_Owner_Resource__c != oldActivity.Activity_Owner_Resource__c) {
				activity.Activity_Owner_Resource_Override__c = true;
				ResourceAssignment selectedResource = activity.Activity_Owner_Resource__c == null ? null : resourcesById.get(activity.Activity_Owner_Resource__c);
				if (activity.Activity_Owner_Resource__c != null && selectedResource == null) {
					activity.addError('Activity Resource overrides require an active Person Resource.');
					continue;
				}
				activity.Activity_Owner_Resource_Display__c = selectedResource == null ? null : selectedResource.resourceName;
				continue;
			}
			if (
				(oldActivity == null && String.isNotBlank(activity.Activity_Owner_Resource_Display__c)) ||
				(oldActivity != null && hasTextChanged(activity.Activity_Owner_Resource_Display__c, oldActivity.Activity_Owner_Resource_Display__c))
			) {
				activity.Activity_Owner_Resource_Override__c = true;
				String editedResourceName = normalizeResourceName(activity.Activity_Owner_Resource_Display__c);
				if (editedResourceName == null) {
					activity.Activity_Owner_Resource__c = null;
					activity.Activity_Owner_Resource_Display__c = null;
					continue;
				}

				List<ResourceAssignment> matches = resourcesByName.get(editedResourceName.toLowerCase());
				if (matches == null || matches.isEmpty()) {
					activity.addError('Enter the exact name of an active Person Resource.');
					continue;
				}
				if (matches.size() > 1) {
					activity.addError('More than one active Person Resource has that name. Edit the Resource lookup directly.');
					continue;
				}
				activity.Activity_Owner_Resource__c = matches[0].resourceId;
				activity.Activity_Owner_Resource_Display__c = matches[0].resourceName;
				continue;
			}
			if (activity.Activity_Owner_Resource_Override__c == true) {
				continue;
			}

			String ownerRole = String.isNotBlank(activity.sitetracker__st_Activity_Owner_Role__c)
				? activity.sitetracker__st_Activity_Owner_Role__c
				: ownerRoleByTemplateId.get(activity.sitetracker__st_Activity_Template__c);
			ResourceAssignment resolvedResource = getResolvedResource(resourcesByProjectRole, activity.sitetracker__st_Project__c, ownerRole);
			activity.Activity_Owner_Resource__c = resolvedResource == null ? null : resolvedResource.resourceId;
			activity.Activity_Owner_Resource_Display__c = resolvedResource == null ? null : resolvedResource.resourceName;
		}
	}

	public static void refreshActivitiesForProjects(Set<Id> projectIds) {
		if (projectIds == null || projectIds.isEmpty()) {
			return;
		}

		Map<Id, Map<String, ResourceAssignment>> resourcesByProjectRole = getResourcesByProjectRole(projectIds);
		List<sitetracker__st_Activity__c> activitiesToUpdate = new List<sitetracker__st_Activity__c>();

		for (sitetracker__st_Activity__c activity : [
			SELECT
				Id,
				sitetracker__st_Project__c,
				sitetracker__st_Activity_Owner_Role__c,
				sitetracker__st_Activity_Template__c,
				sitetracker__st_Activity_Template__r.sitetracker__Activity_Owner__c,
				Activity_Owner_Resource__c,
				Activity_Owner_Resource_Display__c,
				Activity_Owner_Resource_Override__c
			FROM sitetracker__st_Activity__c
			WHERE sitetracker__st_Project__c IN :projectIds AND Activity_Owner_Resource_Override__c = FALSE
		]) {
			String ownerRole = String.isNotBlank(activity.sitetracker__st_Activity_Owner_Role__c)
				? activity.sitetracker__st_Activity_Owner_Role__c
				: activity.sitetracker__st_Activity_Template__r?.sitetracker__Activity_Owner__c;
			ResourceAssignment resolvedResource = getResolvedResource(resourcesByProjectRole, activity.sitetracker__st_Project__c, ownerRole);
			Id resolvedResourceId = resolvedResource == null ? null : resolvedResource.resourceId;
			String resolvedResourceName = resolvedResource == null ? null : resolvedResource.resourceName;

			if (
				activity.Activity_Owner_Resource__c != resolvedResourceId ||
				activity.Activity_Owner_Resource_Display__c != resolvedResourceName
			) {
				activitiesToUpdate.add(
					new sitetracker__st_Activity__c(
						Id = activity.Id,
						Activity_Owner_Resource__c = resolvedResourceId,
						Activity_Owner_Resource_Display__c = resolvedResourceName
					)
				);
			}
		}

		if (activitiesToUpdate.isEmpty()) {
			return;
		}

		try {
			isApplyingRoleResolution = true;
			Database.update(activitiesToUpdate, false, System.AccessLevel.SYSTEM_MODE);
		} finally {
			isApplyingRoleResolution = false;
		}
	}

	private static Map<Id, String> getOwnerRoleByTemplateId(Set<Id> templateIds) {
		Map<Id, String> ownerRoleByTemplateId = new Map<Id, String>();
		if (templateIds == null || templateIds.isEmpty()) {
			return ownerRoleByTemplateId;
		}

		for (sitetracker__Activity_Template__c template : [
			SELECT Id, sitetracker__Activity_Owner__c
			FROM sitetracker__Activity_Template__c
			WHERE Id IN :templateIds
		]) {
			ownerRoleByTemplateId.put(template.Id, template.sitetracker__Activity_Owner__c);
		}
		return ownerRoleByTemplateId;
	}

	private static Map<Id, Map<String, ResourceAssignment>> getResourcesByProjectRole(Set<Id> projectIds) {
		Map<Id, Map<String, ResourceAssignment>> resourcesByProjectRole = new Map<Id, Map<String, ResourceAssignment>>();
		if (projectIds == null || projectIds.isEmpty()) {
			return resourcesByProjectRole;
		}

		for (Project_Resource_Role__c projectRole : [
			SELECT Id, Project__c, Role__c, Resource__c, Resource__r.Name
			FROM Project_Resource_Role__c
			WHERE Project__c IN :projectIds
		]) {
			if (!resourcesByProjectRole.containsKey(projectRole.Project__c)) {
				resourcesByProjectRole.put(projectRole.Project__c, new Map<String, ResourceAssignment>());
			}
			resourcesByProjectRole.get(projectRole.Project__c)
				.put(normalizeRole(projectRole.Role__c), new ResourceAssignment(projectRole.Resource__c, projectRole.Resource__r.Name));
		}
		return resourcesByProjectRole;
	}

	private static ResourceAssignment getResolvedResource(
		Map<Id, Map<String, ResourceAssignment>> resourcesByProjectRole,
		Id projectId,
		String ownerRole
	) {
		Map<String, ResourceAssignment> resourcesByRole = resourcesByProjectRole.get(projectId);
		if (resourcesByRole == null) {
			return null;
		}
		return resourcesByRole.get(normalizeRole(ownerRole));
	}

	private static Map<Id, ResourceAssignment> getResourcesById(Set<Id> resourceIds) {
		Map<Id, ResourceAssignment> resourcesById = new Map<Id, ResourceAssignment>();
		if (resourceIds == null || resourceIds.isEmpty()) {
			return resourcesById;
		}

		for (sitetracker__Timesheet_User__c resource : [
			SELECT Id, Name
			FROM sitetracker__Timesheet_User__c
			WHERE Id IN :resourceIds AND sitetracker__Type__c = :RESOURCE_TYPE_PERSON AND sitetracker__Active__c = TRUE
		]) {
			resourcesById.put(resource.Id, new ResourceAssignment(resource.Id, resource.Name));
		}
		return resourcesById;
	}

	private static Map<String, List<ResourceAssignment>> getResourcesByName(Set<String> resourceNames) {
		Map<String, List<ResourceAssignment>> resourcesByName = new Map<String, List<ResourceAssignment>>();
		if (resourceNames == null || resourceNames.isEmpty()) {
			return resourcesByName;
		}

		for (sitetracker__Timesheet_User__c resource : [
			SELECT Id, Name
			FROM sitetracker__Timesheet_User__c
			WHERE Name IN :resourceNames AND sitetracker__Type__c = :RESOURCE_TYPE_PERSON AND sitetracker__Active__c = TRUE
		]) {
			String normalizedName = normalizeResourceName(resource.Name).toLowerCase();
			if (!resourcesByName.containsKey(normalizedName)) {
				resourcesByName.put(normalizedName, new List<ResourceAssignment>());
			}
			resourcesByName.get(normalizedName).add(new ResourceAssignment(resource.Id, resource.Name));
		}
		return resourcesByName;
	}

	private static Boolean hasTextChanged(String newValue, String oldValue) {
		return normalizeResourceName(newValue) != normalizeResourceName(oldValue);
	}

	private static String normalizeResourceName(String resourceName) {
		return String.isBlank(resourceName) ? null : resourceName.trim();
	}
}