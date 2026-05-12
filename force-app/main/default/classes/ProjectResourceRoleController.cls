public with sharing class ProjectResourceRoleController {
	private static final Integer MAX_OPTIONAL_COLUMNS = 3;
	private static final Set<String> COLUMN_ORDER_KEYWORDS = new Set<String>{
		'status',
		'forecastDate',
		'actualDate',
		'owner',
		'duration',
		'predecessor',
		'icon',
		'forecastStartDate',
		'actualStartDate',
		'forecastFinishDate',
		'actualFinishDate'
	};
	private static final Set<String> RESOURCE_OWNER_FIELD_APIS = new Set<String>{
		ProjectResourceRoleService.RESOURCE_OWNER_LOOKUP_FIELD_API,
		ProjectResourceRoleService.RESOURCE_OWNER_DISPLAY_FIELD_API,
		ProjectResourceRoleService.RESOURCE_OWNER_FORMULA_FIELD_API,
		ProjectResourceRoleService.RESOURCE_OWNER_FIELD_API
	};

	public class ProjectResourceRoleRow {
		@AuraEnabled
		public Id id { get; set; }
		@AuraEnabled
		public String role { get; set; }
		@AuraEnabled
		public Id resourceId { get; set; }
		@AuraEnabled
		public String resourceName { get; set; }
		@AuraEnabled
		public Boolean fromTemplate { get; set; }
	}

	public class ScheduleColumnState {
		@AuraEnabled
		public Id projectTemplateId { get; set; }
		@AuraEnabled
		public Boolean resourceOwnerColumnEnabled { get; set; }
	}

	@AuraEnabled(cacheable=true)
	public static List<ProjectResourceRoleRow> getProjectResourceRoles(Id projectId) {
		if (projectId == null) {
			return new List<ProjectResourceRoleRow>();
		}

		sitetracker__Project__c project = [
			SELECT Id, sitetracker__ProjectTemplate__c, sitetracker__ProjectTemplate__r.sitetracker__st_Enable_Enhanced_Scheduling__c
			FROM sitetracker__Project__c
			WHERE Id = :projectId
			LIMIT 1
		];

		Map<String, ProjectResourceRoleRow> rowsByRole = new Map<String, ProjectResourceRoleRow>();
		if (
			project.sitetracker__ProjectTemplate__c != null &&
			project.sitetracker__ProjectTemplate__r.sitetracker__st_Enable_Enhanced_Scheduling__c == true
		) {
			for (AggregateResult roleResult : [
				SELECT sitetracker__Activity_Owner__c role
				FROM sitetracker__Activity_Template__c
				WHERE sitetracker__Project_Template__c = :project.sitetracker__ProjectTemplate__c AND sitetracker__Activity_Owner__c != NULL
				GROUP BY sitetracker__Activity_Owner__c
				ORDER BY sitetracker__Activity_Owner__c
			]) {
				String role = (String) roleResult.get('role');
				ProjectResourceRoleRow row = new ProjectResourceRoleRow();
				row.role = role;
				row.fromTemplate = true;
				rowsByRole.put(ProjectResourceRoleService.normalizeRole(role), row);
			}
		}

		for (Project_Resource_Role__c projectRole : [
			SELECT Id, Role__c, Resource__c, Resource__r.Name
			FROM Project_Resource_Role__c
			WHERE Project__c = :projectId
			ORDER BY Role__c
		]) {
			String normalizedRole = ProjectResourceRoleService.normalizeRole(projectRole.Role__c);
			ProjectResourceRoleRow row = rowsByRole.get(normalizedRole);
			if (row == null) {
				row = new ProjectResourceRoleRow();
				row.role = projectRole.Role__c;
				row.fromTemplate = false;
				rowsByRole.put(normalizedRole, row);
			}
			row.id = projectRole.Id;
			row.resourceId = projectRole.Resource__c;
			row.resourceName = projectRole.Resource__r?.Name;
		}

		List<String> sortedRoleKeys = new List<String>(rowsByRole.keySet());
		sortedRoleKeys.sort();
		List<ProjectResourceRoleRow> sortedRows = new List<ProjectResourceRoleRow>();
		for (String roleKey : sortedRoleKeys) {
			sortedRows.add(rowsByRole.get(roleKey));
		}
		return sortedRows;
	}

	@AuraEnabled(cacheable=true)
	public static ScheduleColumnState getScheduleColumnState(Id projectId) {
		ScheduleColumnState state = new ScheduleColumnState();
		state.resourceOwnerColumnEnabled = false;
		if (projectId == null) {
			return state;
		}

		sitetracker__Project__c project = [
			SELECT
				Id,
				sitetracker__ProjectTemplate__c,
				sitetracker__ProjectTemplate__r.sitetracker__Schedule_Optional_Column_APIs_CSV__c
			FROM sitetracker__Project__c
			WHERE Id = :projectId
			LIMIT 1
		];
		state.projectTemplateId = project.sitetracker__ProjectTemplate__c;
		state.resourceOwnerColumnEnabled = csvContains(
			project.sitetracker__ProjectTemplate__r?.sitetracker__Schedule_Optional_Column_APIs_CSV__c,
			ProjectResourceRoleService.RESOURCE_OWNER_FIELD_API
		);
		return state;
	}

	@AuraEnabled
	public static List<ProjectResourceRoleRow> saveProjectResourceRoles(Id projectId, List<ProjectResourceRoleRow> rows) {
		if (projectId == null) {
			throw new AuraHandledException('Project is required.');
		}
		if (rows == null) {
			rows = new List<ProjectResourceRoleRow>();
		}

		try {
			List<Project_Resource_Role__c> recordsToUpsert = new List<Project_Resource_Role__c>();
			List<Project_Resource_Role__c> recordsToDelete = new List<Project_Resource_Role__c>();

			for (ProjectResourceRoleRow row : rows) {
				if (row == null || String.isBlank(row.role)) {
					continue;
				}
				if (row.resourceId == null) {
					if (row.id != null) {
						recordsToDelete.add(new Project_Resource_Role__c(Id = row.id));
					}
					continue;
				}
				recordsToUpsert.add(
					new Project_Resource_Role__c(
						Id = row.id,
						Project__c = projectId,
						Role__c = row.role,
						Resource__c = row.resourceId
					)
				);
			}

			if (!recordsToDelete.isEmpty()) {
				delete recordsToDelete;
			}
			if (!recordsToUpsert.isEmpty()) {
				upsert recordsToUpsert;
			}
			ProjectResourceRoleService.refreshActivitiesForProjects(new Set<Id>{ projectId });
			return getProjectResourceRoles(projectId);
		} catch (Exception e) {
			throw new AuraHandledException(e.getMessage());
		}
	}

	@AuraEnabled
	public static ScheduleColumnState enableResourceOwnerOptionalColumn(Id projectId) {
		if (projectId == null) {
			throw new AuraHandledException('Project is required.');
		}

		sitetracker__Project__c project = [
			SELECT
				Id,
				sitetracker__ProjectTemplate__c,
				sitetracker__ProjectTemplate__r.sitetracker__Schedule_Optional_Column_APIs_CSV__c,
				sitetracker__ProjectTemplate__r.sitetracker__Schedule_Optional_Column_Labels_CSV__c
			FROM sitetracker__Project__c
			WHERE Id = :projectId
			LIMIT 1
		];
		if (project.sitetracker__ProjectTemplate__c == null) {
			throw new AuraHandledException('Project Template is required.');
		}

		String existingApiCsv = project.sitetracker__ProjectTemplate__r.sitetracker__Schedule_Optional_Column_APIs_CSV__c;
		String existingLabelCsv = project.sitetracker__ProjectTemplate__r.sitetracker__Schedule_Optional_Column_Labels_CSV__c;
		String apiCsv = upsertResourceOwnerApiCsv(existingApiCsv);
		String labelCsv = upsertResourceOwnerLabelCsv(existingApiCsv, existingLabelCsv);
		if (getOptionalFieldCount(apiCsv) > MAX_OPTIONAL_COLUMNS) {
			throw new AuraHandledException(
				'Sitetracker supports up to three optional schedule columns. Remove another optional column before adding Resource.'
			);
		}

		update new sitetracker__Project_Template__c(
			Id = project.sitetracker__ProjectTemplate__c,
			sitetracker__Schedule_Optional_Column_APIs_CSV__c = apiCsv,
			sitetracker__Schedule_Optional_Column_Labels_CSV__c = labelCsv
		);
		return getScheduleColumnState(projectId);
	}

	private static Boolean csvContains(String csv, String value) {
		if (String.isBlank(csv) || String.isBlank(value)) {
			return false;
		}
		for (String item : csv.split(',')) {
			if (item.trim().equalsIgnoreCase(value)) {
				return true;
			}
		}
		return false;
	}

	private static String appendCsvValue(String csv, String value) {
		if (String.isBlank(csv)) {
			return value;
		}
		if (csvContains(csv, value)) {
			return csv;
		}
		return csv + ',' + value;
	}

	private static String replaceCsvValue(String csv, String oldValue, String newValue) {
		if (String.isBlank(csv)) {
			return csv;
		}

		List<String> values = new List<String>();
		Boolean replacementAdded = false;
		for (String item : csv.split(',')) {
			String trimmedItem = item.trim();
			if (String.isBlank(trimmedItem)) {
				continue;
			}
			if (trimmedItem.equalsIgnoreCase(oldValue) || trimmedItem.equalsIgnoreCase(newValue)) {
				if (!replacementAdded) {
					values.add(newValue);
					replacementAdded = true;
				}
			} else {
				values.add(trimmedItem);
			}
		}
		return String.join(values, ',');
	}

	private static String upsertResourceOwnerApiCsv(String apiCsv) {
		List<String> values = new List<String>();
		Boolean resourceColumnAdded = false;
		for (String apiName : splitCsvValues(apiCsv)) {
			if (isResourceOwnerField(apiName)) {
				if (!resourceColumnAdded) {
					values.add(ProjectResourceRoleService.RESOURCE_OWNER_FIELD_API);
					resourceColumnAdded = true;
				}
			} else {
				values.add(apiName);
			}
		}
		if (!resourceColumnAdded) {
			values.add(ProjectResourceRoleService.RESOURCE_OWNER_FIELD_API);
		}
		return String.join(values, ',');
	}

	private static String upsertResourceOwnerLabelCsv(String apiCsv, String labelCsv) {
		List<String> apiValues = splitCsvValues(apiCsv);
		List<String> labelValues = splitCsvValues(labelCsv);
		List<String> values = new List<String>();
		Boolean resourceColumnAdded = false;

		for (Integer i = 0; i < apiValues.size(); i++) {
			String apiName = apiValues[i];
			if (isResourceOwnerField(apiName)) {
				if (!resourceColumnAdded) {
					values.add(ProjectResourceRoleService.RESOURCE_OWNER_LABEL);
					resourceColumnAdded = true;
				}
			} else {
				values.add(i < labelValues.size() ? labelValues[i] : apiName);
			}
		}
		if (!resourceColumnAdded) {
			values.add(ProjectResourceRoleService.RESOURCE_OWNER_LABEL);
		}
		return String.join(values, ',');
	}

	private static List<String> splitCsvValues(String csv) {
		List<String> values = new List<String>();
		if (String.isBlank(csv)) {
			return values;
		}
		for (String item : csv.split(',')) {
			String trimmedItem = item.trim();
			if (String.isNotBlank(trimmedItem)) {
				values.add(trimmedItem);
			}
		}
		return values;
	}

	private static Boolean isResourceOwnerField(String apiName) {
		if (String.isBlank(apiName)) {
			return false;
		}
		for (String resourceOwnerFieldApi : RESOURCE_OWNER_FIELD_APIS) {
			if (apiName.trim().equalsIgnoreCase(resourceOwnerFieldApi)) {
				return true;
			}
		}
		return false;
	}

	private static Integer getOptionalFieldCount(String csv) {
		Integer count = 0;
		if (String.isBlank(csv)) {
			return count;
		}
		for (String item : csv.split(',')) {
			String normalizedItem = item.trim();
			if (String.isNotBlank(normalizedItem) && !COLUMN_ORDER_KEYWORDS.contains(normalizedItem)) {
				count++;
			}
		}
		return count;
	}
}