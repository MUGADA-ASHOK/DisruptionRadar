@IsTest
private class DisruptionControllerTest {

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
    static void syncIsBlockedWithoutCustomPermission() {
        User planner = createUser('drplan', 'DR_Planner');
        System.runAs(planner) {
            try {
                DisruptionController.syncUsgs();
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('permission'));
            }
        }
    }

    @IsTest
    static void listFiltersBySearchAndSeverity() {
        insert new List<Disruption_Event__c>{
            new Disruption_Event__c(Name = 'Flood in Chennai', Event_Type__c = 'Flood', Severity__c = 'High',
                Latitude__c = 13, Longitude__c = 80, Event_Time__c = Datetime.now().addDays(-1),
                Source__c = 'Manual', External_Id__c = 'M:1', Status__c = 'New'),
            new Disruption_Event__c(Name = 'Strike in Austin', Event_Type__c = 'Strike', Severity__c = 'Low',
                Latitude__c = 30, Longitude__c = -97, Event_Time__c = Datetime.now().addDays(-1),
                Source__c = 'Manual', External_Id__c = 'M:2', Status__c = 'Active')
        };
        Assert.areEqual(2, DisruptionController.getDisruptions('', '', '').size());
        Assert.areEqual(1, DisruptionController.getDisruptions('chennai', '', '').size());
        Assert.areEqual(1, DisruptionController.getDisruptions('', 'Low', '').size());
        Assert.areEqual(1, DisruptionController.getDisruptions('', '', 'Active').size());
        Assert.areEqual(0, DisruptionController.getDisruptions('chennai', 'Low', '').size());
    }
}