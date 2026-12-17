@IsTest
private class ImpactServiceTest {

    public class Scenario {
        public Account supplier;
        public Supplier_Site__c exposedSite;
        public Component__c part;
        public Disruption_Event__c event;
    }

    /** One exposed site that makes one part, one disruption, one Potential exposure, and some stock. */
    private static Scenario build(Decimal available, Decimal reserved) {
        Scenario s = new Scenario();
        s.supplier = DrTestData.supplier('Exposed Supplier', 90, 'Active');
        s.exposedSite = DrTestData.site(s.supplier, 'Exposed site', 1, 1, 'Active');
        s.part = DrTestData.component('Part X', 'None');
        DrTestData.supplierComponent(s.exposedSite, s.part, 1000, 1, 10);
        s.event = DrTestData.disruption(0, 0, 'High');
        DrTestData.exposure(s.event, s.exposedSite, 'Potential Exposure');
        DrTestData.inventory(s.part, available, reserved);
        return s;
    }

    private static Supplier_Site__c otherSite() {
        Account other = DrTestData.supplier('Other supplier', 90, 'Active');
        return DrTestData.site(other, 'Other site', 40, 40, 'Active');
    }

    private static Impact_Record__c partRecord(Id eventId, Id partId) {
        return [
            SELECT Required_Qty__c, Net_Available_Qty__c, Usable_Incoming_Qty__c, Excluded_Incoming_Qty__c,
                   Late_Incoming_Qty__c, Shortage_Qty__c, Affected_Order_Count__c, Revenue_At_Risk__c
            FROM Impact_Record__c WHERE Disruption_Event__c = :eventId AND Component__c = :partId
        ];
    }

    @IsTest
    static void noShortageWhenStockCoversDemand() {
        Scenario s = build(1200, 200);                                   // net 1000
        Customer_Order__c o = DrTestData.order('CO-T1', 10, 50000);
        DrTestData.orderLine(o, s.part, 800);

        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(1000, rec.Net_Available_Qty__c);
        Assert.areEqual(800, rec.Required_Qty__c);
        Assert.areEqual(0, rec.Shortage_Qty__c);
        Assert.areEqual(0, r.affectedOrders);
        Assert.areEqual(0, r.revenueAtRisk);
    }

    @IsTest
    static void shortageIsDemandMinusNetStock() {
        Scenario s = build(500, 200);                                    // net 300
        Customer_Order__c o = DrTestData.order('CO-T2', 10, 70000);
        DrTestData.orderLine(o, s.part, 1000);

        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(700, partRecord(s.event.Id, s.part.Id).Shortage_Qty__c);
        Assert.areEqual(1, r.affectedOrders);
        Assert.areEqual(70000, r.revenueAtRisk);
    }

    @IsTest
    static void incomingSupplyThatArrivesInTimeIsCounted() {
        Scenario s = build(200, 0);
        DrTestData.incoming(otherSite(), s.part, 400, 0, 5, 'Open');     // arrives before the order
        Customer_Order__c o = DrTestData.order('CO-T3', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(0, rec.Shortage_Qty__c);
        Assert.areEqual(400, rec.Usable_Incoming_Qty__c);
    }

    @IsTest
    static void incomingSupplyOnTheRequiredDateIsCounted() {
        Scenario s = build(200, 0);
        DrTestData.incoming(otherSite(), s.part, 400, 0, 10, 'Open');    // arrives exactly on the due date
        Customer_Order__c o = DrTestData.order('CO-T4', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(0, partRecord(s.event.Id, s.part.Id).Shortage_Qty__c);
    }

    @IsTest
    static void lateIncomingSupplyIsShownButNotCounted() {
        Scenario s = build(200, 0);
        DrTestData.incoming(otherSite(), s.part, 400, 0, 20, 'Open');    // arrives after the due date
        Customer_Order__c o = DrTestData.order('CO-T5', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(300, rec.Shortage_Qty__c);
        Assert.areEqual(0, rec.Usable_Incoming_Qty__c);
        Assert.areEqual(400, rec.Late_Incoming_Qty__c);
    }

    @IsTest
    static void alreadyAllocatedIncomingSupplyIsNotCounted() {
        Scenario s = build(200, 0);
        DrTestData.incoming(otherSite(), s.part, 400, 400, 5, 'Open');   // all of it allocated elsewhere
        Customer_Order__c o = DrTestData.order('CO-T6', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(0, rec.Usable_Incoming_Qty__c);
        Assert.areEqual(300, rec.Shortage_Qty__c);
    }

    @IsTest
    static void partlyAllocatedSupplyCountsOnlyTheFreePart() {
        Scenario s = build(200, 0);
        DrTestData.incoming(otherSite(), s.part, 400, 150, 5, 'Open');   // 250 free
        Customer_Order__c o = DrTestData.order('CO-T7', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(250, rec.Usable_Incoming_Qty__c);
        Assert.areEqual(50, rec.Shortage_Qty__c);
    }

    @IsTest
    static void incomingFromAnExposedSiteIsExcluded() {
        Scenario s = build(200, 0);
        DrTestData.incoming(s.exposedSite, s.part, 400, 0, 5, 'Open');
        Customer_Order__c o = DrTestData.order('CO-T8', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(400, rec.Excluded_Incoming_Qty__c);
        Assert.areEqual(0, rec.Usable_Incoming_Qty__c);
        Assert.areEqual(300, rec.Shortage_Qty__c);
    }

    @IsTest
    static void receivedAndCancelledPurchaseOrdersAreIgnored() {
        Scenario s = build(200, 0);
        Supplier_Site__c other = otherSite();
        DrTestData.incoming(other, s.part, 400, 0, -5, 'Received');
        DrTestData.incoming(other, s.part, 400, 0, 5, 'Cancelled');
        Customer_Order__c o = DrTestData.order('CO-T9', 10, 1000);
        DrTestData.orderLine(o, s.part, 500);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(0, rec.Usable_Incoming_Qty__c);
        Assert.areEqual(300, rec.Shortage_Qty__c);
    }

    @IsTest
    static void revenueIsCountedOncePerOrder() {
        Scenario s = build(0, 0);
        Component__c partY = DrTestData.component('Part Y', 'None');
        DrTestData.supplierComponent(s.exposedSite, partY, 1000, 1, 10);
        DrTestData.inventory(partY, 0, 0);
        Customer_Order__c o = DrTestData.order('CO-T10', 10, 100000);      // one order, two short parts
        DrTestData.orderLine(o, s.part, 10);
        DrTestData.orderLine(o, partY, 10);

        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(1, r.affectedOrders);
        Assert.areEqual(100000, r.revenueAtRisk);
        Assert.areEqual(1, [SELECT COUNT() FROM Impact_Order__c]);
        Assert.areEqual(100000, partRecord(s.event.Id, s.part.Id).Revenue_At_Risk__c);
        Assert.areEqual(100000, partRecord(s.event.Id, partY.Id).Revenue_At_Risk__c);
        Disruption_Event__c ev = [SELECT Revenue_At_Risk__c, Affected_Order_Count__c FROM Disruption_Event__c WHERE Id = :s.event.Id];
        Assert.areEqual(100000, ev.Revenue_At_Risk__c);
        Assert.areEqual(1, ev.Affected_Order_Count__c);
    }

    @IsTest
    static void ordersAreServedEarliestFirst() {
        Scenario s = build(1500, 300);                                   // net 1200, as C-100 in the seed data
        DrTestData.orderLine(DrTestData.order('CO-D12', 12, 320000), s.part, 500);
        DrTestData.orderLine(DrTestData.order('CO-D25', 25, 250000), s.part, 800);
        DrTestData.orderLine(DrTestData.order('CO-D30', 30, 180000), s.part, 600);

        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(700, partRecord(s.event.Id, s.part.Id).Shortage_Qty__c);
        Assert.areEqual(2, r.affectedOrders);                            // the 12-day order is fully covered
        Assert.areEqual(430000, r.revenueAtRisk);
    }

    @IsTest
    static void negativeNetStockIsShownAndShortageIsCappedAtDemand() {
        Scenario s = build(100, 300);                                    // net minus 200
        Customer_Order__c o = DrTestData.order('CO-T11', 10, 1000);
        DrTestData.orderLine(o, s.part, 100);

        ImpactService.analyze(s.event.Id, false);

        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(-200, rec.Net_Available_Qty__c);
        Assert.areEqual(100, rec.Shortage_Qty__c);
    }

    @IsTest
    static void partWithNoDemandIsRecordedWithZeroShortage() {
        Scenario s = build(500, 0);
        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);
        Impact_Record__c rec = partRecord(s.event.Id, s.part.Id);
        Assert.areEqual(0, rec.Required_Qty__c);
        Assert.areEqual(0, rec.Shortage_Qty__c);
        Assert.areEqual(1, r.impactedComponents);
    }

    @IsTest
    static void aPartOnlyOnAnExposedPurchaseOrderIsStillImpacted() {
        Account sup = DrTestData.supplier('PO only supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(sup, 'PO only site', 1, 1, 'Active');
        Component__c part = DrTestData.component('PO only part', 'None');
        Disruption_Event__c ev = DrTestData.disruption(0, 0, 'High');
        DrTestData.exposure(ev, site, 'Potential Exposure');
        DrTestData.incoming(site, part, 100, 0, 5, 'Open');

        ImpactService.ImpactResult r = ImpactService.analyze(ev.Id, false);

        Assert.areEqual(1, r.impactedComponents);
        Assert.areEqual(100, partRecord(ev.Id, part.Id).Excluded_Incoming_Qty__c);
    }

    @IsTest
    static void runningTwiceDoesNotDuplicateResults() {
        Scenario s = build(0, 0);
        DrTestData.orderLine(DrTestData.order('CO-T12', 10, 1000), s.part, 10);
        ImpactService.analyze(s.event.Id, false);
        ImpactService.analyze(s.event.Id, false);
        Assert.areEqual(1, [SELECT COUNT() FROM Impact_Record__c]);
        Assert.areEqual(1, [SELECT COUNT() FROM Impact_Order__c]);
    }

    @IsTest
    static void confirmedOnlyIgnoresPotentialSites() {
        Scenario s = build(0, 0);
        Assert.areEqual(0, ImpactService.analyze(s.event.Id, true).exposedSites);
        Exposure_Record__c exposure = [SELECT Id FROM Exposure_Record__c LIMIT 1];
        ExposureService.changeStatus(exposure.Id, 'Confirmed Disruption', 'Confirmed by the supplier');
        Assert.areEqual(1, ImpactService.analyze(s.event.Id, true).exposedSites);
    }

    @IsTest
    static void clearedSitesAreIgnoredAndOldResultsAreRemoved() {
        Scenario s = build(0, 0);
        DrTestData.orderLine(DrTestData.order('CO-T13', 10, 1000), s.part, 10);
        ImpactService.analyze(s.event.Id, false);
        Assert.areEqual(1, [SELECT COUNT() FROM Impact_Record__c]);

        Exposure_Record__c exposure = [SELECT Id FROM Exposure_Record__c LIMIT 1];
        ExposureService.changeStatus(exposure.Id, 'Cleared', 'Supplier confirmed no damage');
        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(0, r.exposedSites);
        Assert.areEqual(0, [SELECT COUNT() FROM Impact_Record__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM Impact_Order__c]);
    }

    @IsTest
    static void oneHundredOrdersAreHandledTogether() {
        Scenario s = build(0, 0);
        List<Customer_Order__c> orders = new List<Customer_Order__c>();
        for (Integer i = 0; i < 100; i++) {
            orders.add(new Customer_Order__c(Name = 'BULK-' + i, Customer_Name__c = 'Bulk', Status__c = 'Open',
                Required_Date__c = Date.today().addDays(10 + i), Order_Value__c = 1000));
        }
        insert orders;
        List<Customer_Order_Line__c> lines = new List<Customer_Order_Line__c>();
        for (Customer_Order__c o : orders) {
            lines.add(new Customer_Order_Line__c(Customer_Order__c = o.Id, Component__c = s.part.Id, Required_Qty__c = 10));
        }
        insert lines;

        ImpactService.ImpactResult r = ImpactService.analyze(s.event.Id, false);

        Assert.areEqual(100, r.affectedOrders);
        Assert.areEqual(100000, r.revenueAtRisk);
        Assert.areEqual(1000, partRecord(s.event.Id, s.part.Id).Shortage_Qty__c);
    }
}