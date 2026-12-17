@IsTest
private class SourcingControllerTest {

    private static User createUser(String alias, String permSetName) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(Alias = alias, Email = alias + '@example.com', EmailEncodingKey = 'UTF-8',
            LastName = alias, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles', Username = alias + System.currentTimeMillis() + '@example.com');
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :permSetName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    @IsTest
    static void aPlannerCanReadTheEvaluation() {
        Account supplier = DrTestData.supplier('Exposed supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(supplier, 'Exposed site', 1, 1, 'Active');
        Component__c part = DrTestData.component('Controller part', 'None');
        DrTestData.supplierComponent(site, part, 1000, 2, 10);
        Disruption_Event__c ev = DrTestData.disruption(1, 1, 'High');
        DrTestData.exposure(ev, site, 'Potential Exposure');
        DrTestData.inventory(part, 100, 0);
        DrTestData.orderLine(DrTestData.order('CO-CTL', 10, 5000), part, 500);
        ImpactService.analyze(ev.Id, false);
        User planner = createUser('plan3', 'DR_Planner');

        System.runAs(planner) {
            List<SupplierEvaluationService.ComponentEvaluation> result = SourcingController.getEvaluations(ev.Id);
            Assert.areEqual(1, result.size());
            Assert.areEqual(400, result[0].requiredQty);
            Assert.areEqual(1, SourcingController.getSourcingDisruptions().size());
        }
    }
}