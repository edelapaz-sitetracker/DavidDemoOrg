@IsTest
private class ProjectResourceRoleServiceTest {
	private class TestData {
		Id projectTemplateId;
		Id projectId;
		Id activityTemplateId;
		Id resourceId;
		String resourceName;
	}

	@IsTest
	static void normalizesRolesAndBuildsProjectRoleKeys() {
		Id projectId = fakeId(sitetracker__Project__c.SObjectType, 1);

		Assert.areEqual('project manager', ProjectResourceRoleService.normalizeRole(' Project Manager '));
		Assert.areEqual(
			String.valueOf(projectId) + ':project manager',
			ProjectResourceRoleService.buildProjectRoleKey(projectId, 'Project Manager')
		);
		Assert.isNull(ProjectResourceRoleService.buildProjectRoleKey(null, 'Project Manager'));
		Assert.isNull(ProjectResourceRoleService.buildProjectRoleKey(projectId, null));
	}

	@IsTest
	static void duplicateProjectRoleRowsAreRejectedBeforeSave() {
		Id projectId = fakeId(sitetracker__Project__c.SObjectType, 2);
		Id resourceId = fakeId(sitetracker__Timesheet_User__c.SObjectType, 1);

		List<Project_Resource_Role__c> rows = new List<Project_Resource_Role__c>{
			new Project_Resource_Role__c(Project__c = projectId, Role__c = ' PM ', Resource__c = resourceId),
			new Project_Resource_Role__c(Project__c = projectId, Role__c = 'pm', Resource__c = resourceId)
		};

		ProjectResourceRoleTriggerHandler.beforeSave(rows);

		Assert.areEqual('PM', rows[0].Role__c);
		Assert.areEqual(String.valueOf(projectId) + ':pm', rows[0].Project_Role_Key__c);
		Assert.isTrue(rows[0].hasErrors(), 'First duplicate row should receive a validation error.');
		Assert.isTrue(rows[1].hasErrors(), 'Second duplicate row should receive a validation error.');
	}

	@IsTest
	static void directResourceEditMarksActivityOverride() {
		Id activityId = fakeId(sitetracker__st_Activity__c.SObjectType, 1);
		Id projectId = fakeId(sitetracker__Project__c.SObjectType, 3);
		Id oldResourceId = fakeId(sitetracker__Timesheet_User__c.SObjectType, 2);
		Id newResourceId = fakeId(sitetracker__Timesheet_User__c.SObjectType, 3);

		sitetracker__st_Activity__c oldActivity = new sitetracker__st_Activity__c(
			Id = activityId,
			Activity_Owner_Resource__c = oldResourceId
		);
		sitetracker__st_Activity__c newActivity = new sitetracker__st_Activity__c(
			Id = activityId,
			sitetracker__st_Project__c = projectId,
			sitetracker__st_Activity_Owner_Role__c = 'PM',
			Activity_Owner_Resource__c = newResourceId
		);

		ProjectResourceRoleActTriggerHandler.beforeSave(
			new List<sitetracker__st_Activity__c>{ newActivity },
			new Map<Id, sitetracker__st_Activity__c>{ activityId => oldActivity }
		);

		Assert.isTrue(newActivity.Activity_Owner_Resource_Override__c);
	}

	@IsTest
	static void controllerHandlesNullInputsWithoutQueries() {
		Assert.areEqual(0, ProjectResourceRoleController.getProjectResourceRoles(null).size());
		Assert.isFalse(ProjectResourceRoleController.getScheduleColumnState(null).resourceOwnerColumnEnabled);

		Boolean saveFailed = false;
		try {
			ProjectResourceRoleController.saveProjectResourceRoles(null, new List<ProjectResourceRoleController.ProjectResourceRoleRow>());
		} catch (AuraHandledException e) {
			saveFailed = true;
		}
		Assert.isTrue(saveFailed, 'Saving without a Project should fail.');

		Boolean enableFailed = false;
		try {
			ProjectResourceRoleController.enableResourceOwnerOptionalColumn(null);
		} catch (AuraHandledException e) {
			enableFailed = true;
		}
		Assert.isTrue(enableFailed, 'Adding the optional column without a Project should fail.');
	}

	@IsTest
	static void afterRoleChangeRefreshIsSafeWhenNoActivitiesExist() {
		ProjectResourceRoleTriggerHandler.afterChange(
			new List<Project_Resource_Role__c>{
				new Project_Resource_Role__c(Project__c = fakeId(sitetracker__Project__c.SObjectType, 4), Role__c = 'PM')
			}
		);
	}

	@IsTest
	static void projectResourceRoleDmlPopulatesKeyAndRejectsDuplicateRoles() {
		TestData data = createEnhancedScheduleData();

		Project_Resource_Role__c row = new Project_Resource_Role__c(
			Project__c = data.projectId,
			Role__c = 'Project Manager',
			Resource__c = data.resourceId
		);
		insert row;

		row = [SELECT Project_Role_Key__c, Role__c FROM Project_Resource_Role__c WHERE Id = :row.Id];
		Assert.areEqual('Project Manager', row.Role__c);
		Assert.areEqual(String.valueOf(data.projectId) + ':project manager', row.Project_Role_Key__c);

		Database.SaveResult duplicateResult = Database.insert(
			new Project_Resource_Role__c(Project__c = data.projectId, Role__c = ' project manager ', Resource__c = data.resourceId),
			false
		);
		Assert.isFalse(duplicateResult.isSuccess(), 'Duplicate Project + Role rows should be rejected.');
		Assert.isTrue(
			duplicateResult.getErrors()[0].getMessage().contains('Only one Resource can be assigned'),
			'Duplicate validation message should be clear.'
		);
	}

	@IsTest
	static void activityTriggerResolvesResourceFromProjectRole() {
		TestData data = createEnhancedScheduleData();
		insert new Project_Resource_Role__c(Project__c = data.projectId, Role__c = 'Project Manager', Resource__c = data.resourceId);

		sitetracker__st_Activity__c activity = new sitetracker__st_Activity__c(
			Name = 'Resource Role Test Activity',
			sitetracker__st_Project__c = data.projectId,
			sitetracker__st_Activity_Template__c = data.activityTemplateId,
			sitetracker__st_Activity_Owner_Role__c = 'Project Manager',
			sitetracker__st_Activity_Type__c = 'Activity'
		);
		insert activity;

		activity = [
			SELECT Activity_Owner_Resource__c, Activity_Owner_Resource_Display__c, Activity_Owner_Resource_Override__c
			FROM sitetracker__st_Activity__c
			WHERE Id = :activity.Id
		];
		Assert.areEqual(data.resourceId, activity.Activity_Owner_Resource__c);
		Assert.areEqual(data.resourceName, activity.Activity_Owner_Resource_Display__c);
		Assert.isFalse(activity.Activity_Owner_Resource_Override__c);

		update new sitetracker__st_Activity__c(Id = activity.Id, Activity_Owner_Resource__c = data.resourceId);
		activity = [
			SELECT Activity_Owner_Resource_Override__c
			FROM sitetracker__st_Activity__c
			WHERE Id = :activity.Id
		];
		Assert.isFalse(activity.Activity_Owner_Resource_Override__c, 'Saving the same Resource should not mark an override.');
	}

	@IsTest
	static void editableResourceDisplayUpdatesLookupAndMarksOverride() {
		TestData data = createEnhancedScheduleData();
		insert new Project_Resource_Role__c(Project__c = data.projectId, Role__c = 'Project Manager', Resource__c = data.resourceId);

		sitetracker__Timesheet_User__c overrideResource = new sitetracker__Timesheet_User__c(
			Name = 'ABS Override Resource ' + DateTime.now().getTime(),
			sitetracker__Type__c = 'Person',
			sitetracker__Active__c = true
		);
		insert overrideResource;

		sitetracker__st_Activity__c activity = new sitetracker__st_Activity__c(
			Name = 'Editable Resource Test Activity',
			sitetracker__st_Project__c = data.projectId,
			sitetracker__st_Activity_Template__c = data.activityTemplateId,
			sitetracker__st_Activity_Owner_Role__c = 'Project Manager',
			sitetracker__st_Activity_Type__c = 'Activity'
		);
		insert activity;

		update new sitetracker__st_Activity__c(Id = activity.Id, Activity_Owner_Resource_Display__c = overrideResource.Name);

		activity = [
			SELECT Activity_Owner_Resource__c, Activity_Owner_Resource_Display__c, Activity_Owner_Resource_Override__c
			FROM sitetracker__st_Activity__c
			WHERE Id = :activity.Id
		];
		Assert.areEqual(overrideResource.Id, activity.Activity_Owner_Resource__c);
		Assert.areEqual(overrideResource.Name, activity.Activity_Owner_Resource_Display__c);
		Assert.isTrue(activity.Activity_Owner_Resource_Override__c);
	}

	@IsTest
	static void controllerLoadsSavesAndDeletesProjectResourceRoles() {
		TestData data = createEnhancedScheduleData();

		List<ProjectResourceRoleController.ProjectResourceRoleRow> initialRows = ProjectResourceRoleController.getProjectResourceRoles(
			data.projectId
		);
		Assert.areEqual(1, initialRows.size(), 'Template owner role should appear before a Resource is assigned.');
		Assert.areEqual('Project Manager', initialRows[0].role);
		Assert.isTrue(initialRows[0].fromTemplate);
		Assert.isNull(initialRows[0].resourceId);

		ProjectResourceRoleController.ProjectResourceRoleRow saveRow = new ProjectResourceRoleController.ProjectResourceRoleRow();
		saveRow.role = 'Project Manager';
		saveRow.resourceId = data.resourceId;

		List<ProjectResourceRoleController.ProjectResourceRoleRow> savedRows = ProjectResourceRoleController.saveProjectResourceRoles(
			data.projectId,
			new List<ProjectResourceRoleController.ProjectResourceRoleRow>{ saveRow }
		);
		Assert.areEqual(1, savedRows.size());
		Assert.isNotNull(savedRows[0].id);
		Assert.areEqual(data.resourceId, savedRows[0].resourceId);
		Assert.isTrue(String.isNotBlank(savedRows[0].resourceName));

		ProjectResourceRoleController.ProjectResourceRoleRow deleteRow = new ProjectResourceRoleController.ProjectResourceRoleRow();
		deleteRow.id = savedRows[0].id;
		deleteRow.role = savedRows[0].role;
		deleteRow.resourceId = null;

		List<ProjectResourceRoleController.ProjectResourceRoleRow> deletedRows = ProjectResourceRoleController.saveProjectResourceRoles(
			data.projectId,
			new List<ProjectResourceRoleController.ProjectResourceRoleRow>{ deleteRow }
		);
		Assert.areEqual(1, deletedRows.size(), 'Template role should remain after clearing the Resource.');
		Assert.isNull(deletedRows[0].id);
		Assert.isNull(deletedRows[0].resourceId);
		Assert.areEqual(0, [SELECT COUNT() FROM Project_Resource_Role__c WHERE Project__c = :data.projectId]);
	}

	@IsTest
	static void controllerAddsResourceOwnerOptionalColumn() {
		TestData data = createEnhancedScheduleData();

		ProjectResourceRoleController.ScheduleColumnState beforeState = ProjectResourceRoleController.getScheduleColumnState(
			data.projectId
		);
		Assert.areEqual(data.projectTemplateId, beforeState.projectTemplateId);
		Assert.isFalse(beforeState.resourceOwnerColumnEnabled);

		ProjectResourceRoleController.ScheduleColumnState afterState = ProjectResourceRoleController.enableResourceOwnerOptionalColumn(
			data.projectId
		);
		Assert.isTrue(afterState.resourceOwnerColumnEnabled);

		sitetracker__Project_Template__c template = [
			SELECT
				sitetracker__Schedule_Optional_Column_APIs_CSV__c,
				sitetracker__Schedule_Optional_Column_Labels_CSV__c
			FROM sitetracker__Project_Template__c
			WHERE Id = :data.projectTemplateId
		];
		Assert.areEqual('Activity_Owner_Resource_Display__c', template.sitetracker__Schedule_Optional_Column_APIs_CSV__c);
		Assert.areEqual('Resource', template.sitetracker__Schedule_Optional_Column_Labels_CSV__c);

		ProjectResourceRoleController.ScheduleColumnState idempotentState = ProjectResourceRoleController.enableResourceOwnerOptionalColumn(
			data.projectId
		);
		Assert.isTrue(idempotentState.resourceOwnerColumnEnabled);
	}

	@IsTest
	static void controllerMigratesLookupOptionalColumnToDisplay() {
		TestData data = createEnhancedScheduleData();
		update new sitetracker__Project_Template__c(
			Id = data.projectTemplateId,
			sitetracker__Schedule_Optional_Column_APIs_CSV__c = 'Activity_Owner_Resource_Override__c,Activity_Owner_Resource__c',
			sitetracker__Schedule_Optional_Column_Labels_CSV__c = 'Override,Resource Lookup'
		);

		ProjectResourceRoleController.ScheduleColumnState beforeState = ProjectResourceRoleController.getScheduleColumnState(
			data.projectId
		);
		Assert.isFalse(beforeState.resourceOwnerColumnEnabled);

		ProjectResourceRoleController.enableResourceOwnerOptionalColumn(data.projectId);

		sitetracker__Project_Template__c template = [
			SELECT
				sitetracker__Schedule_Optional_Column_APIs_CSV__c,
				sitetracker__Schedule_Optional_Column_Labels_CSV__c
			FROM sitetracker__Project_Template__c
			WHERE Id = :data.projectTemplateId
		];
		Assert.areEqual(
			'Activity_Owner_Resource_Override__c,Activity_Owner_Resource_Display__c',
			template.sitetracker__Schedule_Optional_Column_APIs_CSV__c
		);
		Assert.areEqual('Override,Resource', template.sitetracker__Schedule_Optional_Column_Labels_CSV__c);
	}

	private static TestData createEnhancedScheduleData() {
		TestData data = new TestData();
		String suffix = String.valueOf(DateTime.now().getTime()) + String.valueOf(Math.abs(Crypto.getRandomInteger()));

		sitetracker__Project_Template__c template = new sitetracker__Project_Template__c(
			Name = 'ABS Resource Role Test Template ' + suffix,
			sitetracker__Active__c = true,
			sitetracker__st_Enable_Enhanced_Scheduling__c = true
		);
		insert template;
		data.projectTemplateId = template.Id;

		sitetracker__Project__c project = new sitetracker__Project__c(
			sitetracker__ProjectTemplate__c = template.Id
		);
		insert project;
		data.projectId = project.Id;

		sitetracker__Timesheet_User__c resource = new sitetracker__Timesheet_User__c(
			Name = 'ABS Resource Role Test Resource ' + suffix,
			sitetracker__Type__c = 'Person',
			sitetracker__Active__c = true
		);
		insert resource;
		data.resourceId = resource.Id;
		data.resourceName = resource.Name;

		sitetracker__Activity_Template__c activityTemplate = new sitetracker__Activity_Template__c(
			Name = 'ABS Resource Role Test Activity Template ' + suffix,
			sitetracker__Project_Template__c = template.Id,
			sitetracker__Activity_Type__c = 'Activity',
			sitetracker__Activity_Owner__c = 'Project Manager'
		);
		insert activityTemplate;
		data.activityTemplateId = activityTemplate.Id;

		return data;
	}

	private static Id fakeId(Schema.SObjectType sObjectType, Integer sequence) {
		String prefix = sObjectType.getDescribe().getKeyPrefix();
		return Id.valueOf(prefix + String.valueOf(sequence).leftPad(12, '0'));
	}
}