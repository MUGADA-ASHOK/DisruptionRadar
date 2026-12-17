@IsTest
private class ExposureServiceTest {

    private static Map<String, Decimal> radii(Decimal medium) {
        return new Map<String, Decimal>{ 'Low' => 100, 'Medium' => medium, 'High' => 500, 'Critical' => 1000 };
    }

    @IsTest
    static void siteOnTheEdgeIsExposedAndJustPastItIsNot() {
        Account sup = DrTestData.supplier('Edge Supplier', 90, 'Active');
        Supplier_Site__c onEdge = DrTestData.site(sup, 'On edge', 0, 1.0, 'Active');         // 111.19 km
        DrTestData.site(sup, 'Just outside', 0, 1.001, 'Active');                              // 111.31 km
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');

        ExposureService.ExposureResult r = ExposureService.calculate(new Set<Id>{ ev.Id }, radii(111.19));

        Assert.areEqual(1, r.created);
        List<Exposure_Record__c> rows = [SELECT Supplier_Site__c, Distance_Km__c, Exposure_Status__c FROM Exposure_Record__c];
        Assert.areEqual(1, rows.size());
        Assert.areEqual(onEdge.Id, rows[0].Supplier_Site__c);
        Assert.areEqual(111.19, rows[0].Distance_Km__c);
        Assert.areEqual('Potential Exposure', rows[0].Exposure_Status__c);
    }

    @IsTest
    static void supplierWithTwoSitesGetsTwoRecords() {
        Account sup = DrTestData.supplier('Two-site supplier', 90, 'Active');
        DrTestData.site(sup, 'Site A', 0.1, 0.1, 'Active');
        DrTestData.site(sup, 'Site B', 0.2, 0.2, 'Active');
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');

        ExposureService.ExposureResult r = ExposureService.calculate(new Set<Id>{ ev.Id }, radii(250));

        Assert.areEqual(2, r.created);
        Set<Id> suppliers = new Set<Id>();
        for (Exposure_Record__c rec : [SELECT Supplier_Site__r.Supplier__c FROM Exposure_Record__c]) {
            suppliers.add(rec.Supplier_Site__r.Supplier__c);
        }
        Assert.areEqual(1, suppliers.size());
    }

    @IsTest
    static void runningTwiceCreatesNoDuplicatesAndKeepsDecisions() {
        Account sup = DrTestData.supplier('Repeat Supplier', 90, 'Active');
        DrTestData.site(sup, 'Repeat site', 0.1, 0.1, 'Active');
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');

        ExposureService.calculate(new Set<Id>{ ev.Id }, radii(250));
        Exposure_Record__c rec = [SELECT Id FROM Exposure_Record__c LIMIT 1];
        ExposureService.changeStatus(rec.Id, 'Confirmed Disruption', 'Confirmed by phone call');

        ExposureService.ExposureResult second = ExposureService.calculate(new Set<Id>{ ev.Id }, radii(250));

        Assert.areEqual(0, second.created);
        Assert.areEqual(1, second.alreadyExisting);
        Assert.areEqual(1, [SELECT COUNT() FROM Exposure_Record__c]);
        Assert.areEqual('Confirmed Disruption', [SELECT Exposure_Status__c FROM Exposure_Record__c LIMIT 1].Exposure_Status__c);
    }

    @IsTest
    static void inactiveSitesAndClosedDisruptionsAreIgnored() {
        Account sup = DrTestData.supplier('Quiet Supplier', 90, 'Active');
        DrTestData.site(sup, 'Inactive site', 0.1, 0.1, 'Inactive');
        Disruption_Event__c open = DrTestData.disruption(0, 0, 'Medium');
        Assert.areEqual(0, ExposureService.calculate(new Set<Id>{ open.Id }, radii(250)).created);

        DrTestData.site(sup, 'Active site', 0.1, 0.1, 'Active');
        open.Status__c = 'Dismissed';
        update open;
        ExposureService.ExposureResult r = ExposureService.calculate(new Set<Id>{ open.Id }, radii(250));
        Assert.areEqual(1, r.disruptionsSkipped);
        Assert.areEqual(0, r.created);
    }

    @IsTest
    static void twoHundredSitesAreHandledInOneRun() {
        Account sup = DrTestData.supplier('Bulk Supplier', 90, 'Active');
        DrTestData.sites(sup, 200, 0.5, 0.5);
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');

        ExposureService.ExposureResult r = ExposureService.calculate(new Set<Id>{ ev.Id }, radii(250));

        Assert.areEqual(200, r.created);
        Assert.areEqual(200, r.sitesChecked);
        Assert.areEqual(200, ExposureService.calculate(new Set<Id>{ ev.Id }, radii(250)).alreadyExisting);
    }

    @IsTest
    static void statusMovesFollowTheRules() {
        Account sup = DrTestData.supplier('Status Supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(sup, 'Status site', 1, 1, 'Active');
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'Medium');
        Exposure_Record__c rec = DrTestData.exposure(ev, site, 'Potential Exposure');

        ExposureService.changeStatus(rec.Id, 'Confirmed Disruption', 'Factory reported damage');
        ExposureService.changeStatus(rec.Id, 'Cleared', 'Damage turned out minor');
        try {
            ExposureService.changeStatus(rec.Id, 'Confirmed Disruption', 'Trying to reopen it');
            Assert.fail('Expected exception');
        } catch (ExposureService.ExposureException e) {
            Assert.isTrue(e.getMessage().contains('Cannot move'));
        }
    }

    @IsTest
    static void aReasonIsRequired() {
        Account sup = DrTestData.supplier('Reason Supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(sup, 'Reason site', 1, 1, 'Active');
        Exposure_Record__c rec = DrTestData.exposure(DrTestData.disruption(0, 0, 'Medium'), site, 'Potential Exposure');
        try {
            ExposureService.changeStatus(rec.Id, 'Cleared', 'no');
            Assert.fail('Expected exception');
        } catch (ExposureService.ExposureException e) {
            Assert.isTrue(e.getMessage().contains('reason'));
        }
    }
}