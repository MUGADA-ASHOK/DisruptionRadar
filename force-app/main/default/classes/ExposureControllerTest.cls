@IsTest
private class ExposureControllerTest {

    private static User createUser(String alias, String permSetName) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(Alias = alias, Email = alias + '@example.com', EmailEncodingKey = 'UTF-8',
            LastName = alias, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles', Username = alias + System.currentTimeMillis() + '@example.com');
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            if (permSetName != null) {
                PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :permSetName LIMIT 1];
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
            }
        }
        return u;
    }

    @IsTest
    static void plannerCannotConfirmButManagerCan() {
        Account sup = DrTestData.supplier('Perm supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(sup, 'Perm site', 1, 1, 'Active');
        Exposure_Record__c rec = DrTestData.exposure(DrTestData.disruption(0, 0, 'Medium'), site, 'Potential Exposure');
        User planner = createUser('plan2', 'DR_Planner');
        User manager = createUser('mgr2', 'DR_Manager');

        System.runAs(planner) {
            try {
                ExposureController.setStatus(rec.Id, 'Confirmed Disruption', 'Planner trying anyway');
                Assert.fail('Expected the server to refuse');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Confirm_Disruption'));
            }
        }
        System.runAs(manager) {
            ExposureController.setStatus(rec.Id, 'Confirmed Disruption', 'Site confirmed down');
            Assert.areEqual(1, ExposureController.getExposures([SELECT Disruption_Event__c FROM Exposure_Record__c LIMIT 1].Disruption_Event__c).size());
        }
        Assert.areEqual('Confirmed Disruption', [SELECT Exposure_Status__c FROM Exposure_Record__c WHERE Id = :rec.Id].Exposure_Status__c);
    }

    @IsTest
    static void userWithoutRunAnalysisIsRefused() {
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');
        User nobody = createUser('nobody1', null);
        System.runAs(nobody) {
            try {
                ExposureController.runExposure(ev.Id);
                Assert.fail('Expected the server to refuse');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Run_Analysis'));
            }
        }
    }
}