@IsTest
private class AbsFileMigratorControllerTest {
    @IsTest
    static void saveCheckpoint_createsJobAndUpsertsItems() {
        AbsFileMigratorTypes.SaveCheckpointRequest request =
            new AbsFileMigratorTypes.SaveCheckpointRequest();
        request.folderName = 'Migration Source';
        request.status = 'Running';
        request.settingsJson = '{"concurrency":6}';
        request.checkpointJson = '{"completed":1}';
        request.stats = new AbsFileMigratorTypes.JobStats();
        request.stats.discovered = 2;
        request.stats.completed = 1;
        request.stats.ok = 1;
        request.stats.bytesOk = 42;
        request.items = new List<AbsFileMigratorTypes.CheckpointItem>{
            buildItem('a.txt::42::1', 'a.txt', 'folder/a.txt', 'Uploaded')
        };

        AbsFileMigratorTypes.SaveCheckpointResult result =
            AbsFileMigratorController.saveCheckpoint(JSON.serialize(request));

        System.assertNotEquals(null, result.jobId);
        System.assertEquals(1, result.itemCount);

        Abs_File_Migrator_Job__c job = [
            SELECT Id,
                FolderName__c,
                Status__c,
                DiscoveredCount__c,
                CompletedCount__c,
                SuccessCount__c,
                UploadedBytes__c
            FROM Abs_File_Migrator_Job__c
            WHERE Id = :result.jobId
        ];
        System.assertEquals('Migration Source', job.FolderName__c);
        System.assertEquals('Running', job.Status__c);
        System.assertEquals(2, job.DiscoveredCount__c);
        System.assertEquals(1, job.CompletedCount__c);
        System.assertEquals(1, job.SuccessCount__c);
        System.assertEquals(42, job.UploadedBytes__c);

        request.jobId = result.jobId;
        request.items = new List<AbsFileMigratorTypes.CheckpointItem>{
            buildItem('a.txt::42::1', 'a.txt', 'folder/a.txt', 'Failed')
        };
        AbsFileMigratorController.saveCheckpoint(JSON.serialize(request));

        List<Abs_File_Migrator_Item__c> items = [
            SELECT Id,
                Status__c,
                FileName__c,
                RelativePath__c
            FROM Abs_File_Migrator_Item__c
            WHERE Job__c = :result.jobId
        ];
        System.assertEquals(1, items.size(), 'Expected external-id upsert.');
        System.assertEquals('Failed', items[0].Status__c);
        System.assertEquals('a.txt', items[0].FileName__c);
        System.assertEquals('folder/a.txt', items[0].RelativePath__c);
    }

    @IsTest
    static void resolveTargets_supportsRecordNameAndUniqueField() {
        Account account = new Account(Name = 'Resolve Me', AccountNumber = 'FM-100');
        insert account;

        AbsFileMigratorTypes.ResolveTargetsRequest byName =
            new AbsFileMigratorTypes.ResolveTargetsRequest();
        byName.matchBy = 'Record Name';
        byName.objectApiName = 'Account';
        byName.values = new List<String>{ 'Resolve Me', 'Missing' };

        AbsFileMigratorTypes.ResolveTargetsResult nameResult =
            AbsFileMigratorController.resolveTargets(JSON.serialize(byName));

        System.assertEquals(String.valueOf(account.Id), nameResult.resolvedIds.get('Resolve Me'));
        System.assertEquals(true, nameResult.warnings.contains('No match found: Missing'));

        AbsFileMigratorTypes.ResolveTargetsRequest byUnique =
            new AbsFileMigratorTypes.ResolveTargetsRequest();
        byUnique.matchBy = 'Unique Identifier';
        byUnique.objectApiName = 'Account';
        byUnique.fieldApiName = 'AccountNumber';
        byUnique.values = new List<String>{ 'FM-100' };

        AbsFileMigratorTypes.ResolveTargetsResult uniqueResult =
            AbsFileMigratorController.resolveTargets(JSON.serialize(byUnique));

        System.assertEquals(String.valueOf(account.Id), uniqueResult.resolvedIds.get('FM-100'));
    }

    @IsTest
    static void resolveTargets_rejectsInvalidObjectAndField() {
        assertResolveFailure('{"matchBy":"Record Name","objectApiName":"Nope__c","values":["A"]}');
        assertResolveFailure(
            '{"matchBy":"Unique Identifier","objectApiName":"Account","fieldApiName":"Nope__c","values":["A"]}'
        );
    }

    private static AbsFileMigratorTypes.CheckpointItem buildItem(
        String fingerprint,
        String fileName,
        String relativePath,
        String status
    ) {
        AbsFileMigratorTypes.CheckpointItem item =
            new AbsFileMigratorTypes.CheckpointItem();
        item.fingerprint = fingerprint;
        item.fileName = fileName;
        item.relativePath = relativePath;
        item.sizeBytes = 42;
        item.lastModified = 1;
        item.status = status;
        item.contentVersionId = '068000000000001AAA';
        item.contentDocumentId = '069000000000001AAA';
        item.linkedEntityId = '001000000000001AAA';
        item.resultJson = '{"status":"' + status + '"}';
        return item;
    }

    private static void assertResolveFailure(String requestJson) {
        try {
            AbsFileMigratorController.resolveTargets(requestJson);
            System.assert(false, 'Expected a handled exception.');
        } catch (AuraHandledException ex) {
            System.assert(String.isNotBlank(ex.getMessage()));
        }
    }
}