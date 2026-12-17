@IsTest
private class SupplierEvaluationServiceTest {

    public class Scenario {
        public Disruption_Event__c event;
        public Component__c part;
        public Supplier_Site__c exposedSite;
    }

    private static Supplier_Site__c alt(Component__c part, String name, Decimal reliability, String supplierStatus,
            String siteStatus, Decimal lat, Decimal lon, Decimal available, Decimal cost, Integer lead, Integer certExpiryDays) {
        Account sup = DrTestData.supplier(name + ' supplier', reliability, supplierStatus);
        Supplier_Site__c site = DrTestData.site(sup, name + ' site', lat, lon, siteStatus);
        DrTestData.supplierComponent(site, part, available, cost, lead);
        DrTestData.certificate(sup, 'ISO 9001', certExpiryDays);
        return site;
    }

    /** Net stock 1200 and one order for orderQty due in 12 days, so the shortage is orderQty minus 1200. */
    private static Scenario build(Decimal orderQty) {
        Scenario s = new Scenario();
        Account exposedSupplier = DrTestData.supplier('Exposed supplier', 92, 'Active');
        s.exposedSite = DrTestData.site(exposedSupplier, 'Exposed site', 24.8138, 120.9675, 'Active');
        s.part = DrTestData.component('Part C100', 'ISO 9001');
        DrTestData.supplierComponent(s.exposedSite, s.part, 5000, 4.2, 14);
        DrTestData.certificate(exposedSupplier, 'ISO 9001', 365);
        s.event = DrTestData.disruption(24.8138, 120.9675, 'High');
        DrTestData.exposure(s.event, s.exposedSite, 'Potential Exposure');
        DrTestData.inventory(s.part, 1200, 0);
        DrTestData.orderLine(DrTestData.order('CO-EV', 12, 100000), s.part, orderQty);
        return s;
    }

    private static void addSeedLikeAlternatives(Component__c part) {
        alt(part, 'Tokyo', 95, 'Active', 'Active', 35.1815, 136.9066, 3500, 5.10, 10, 400);
        alt(part, 'Nordic', 88, 'Active', 'Active', 57.7089, 11.9746, 2000, 4.80, 21, 365);
        alt(part, 'Bharat', 80, 'Active', 'Active', 13.0827, 80.2707, 1500, 3.90, 25, 300);
        alt(part, 'LoneStar', 75, 'Active', 'Active', 30.2672, -97.7431, 5500, 3.70, 7, -120);
        alt(part, 'Baja', 70, 'Active', 'Active', 32.5149, -117.0382, 200, 3.50, 6, 200);
        alt(part, 'Legacy', 60, 'Inactive', 'Inactive', 48.7758, 9.1829, 3000, 3.00, 5, 200);
    }

    private static SupplierEvaluationService.ComponentEvaluation evaluate(Scenario s) {
        ImpactService.analyze(s.event.Id, false);
        return SupplierEvaluationService.evaluate(s.event.Id, s.part.Id);
    }

    private static SupplierEvaluationService.Candidate named(
        List<SupplierEvaluationService.Candidate> candidates, String siteName) {
    for (SupplierEvaluationService.Candidate c : candidates) {
        if (c.siteName == siteName) { return c; }
    }
    return null;
    }

    private static String reasons(SupplierEvaluationService.Candidate c) {
        return String.join(c.rejectionReasons, ' | ');
    }

    @IsTest
    static void rejectionsShowTheRightReasons() {
        Scenario s = build(1900);                       // shortage 700
        addSeedLikeAlternatives(s.part);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.areEqual(700, ev.requiredQty);
        Assert.areEqual(3, ev.eligible.size());
        Assert.areEqual(4, ev.rejected.size());
        Assert.isTrue(reasons(named(ev.rejected, 'Exposed site')).contains('disruption zone'));
        Assert.isTrue(reasons(named(ev.rejected, 'LoneStar site')).contains('expired'));
        Assert.isTrue(reasons(named(ev.rejected, 'Baja site')).contains('capacity'));
        Assert.isTrue(reasons(named(ev.rejected, 'Legacy site')).contains('Inactive'));
    }

    @IsTest
    static void rankingAndScoresMatchTheHandCalculation() {
        Scenario s = build(1900);
        addSeedLikeAlternatives(s.part);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.areEqual('Tokyo site', ev.eligible[0].siteName);
        Assert.areEqual('Nordic site', ev.eligible[1].siteName);
        Assert.areEqual('Bharat site', ev.eligible[2].siteName);
        Assert.areEqual(1, ev.eligible[0].rank);

        SupplierEvaluationService.Candidate tokyo = ev.eligible[0];
        Assert.areEqual(100, tokyo.breakdown[0].score);          // capacity
        Assert.areEqual(100, tokyo.breakdown[1].score);          // lead time
        Assert.areEqual(95, tokyo.breakdown[2].score);           // reliability
        Assert.areEqual(0, tokyo.breakdown[3].score);            // cost
        Assert.areEqual(0, tokyo.breakdown[4].score);            // geography: nearest of the three
        Assert.areEqual(68.75, tokyo.totalScore);

        SupplierEvaluationService.Candidate nordic = ev.eligible[1];
        Assert.areEqual(25, nordic.breakdown[0].score);
        Assert.areEqual(26.67, nordic.breakdown[1].score);
        Assert.areEqual(25, nordic.breakdown[3].score);
        Assert.isTrue(Math.abs(nordic.totalScore - 48.58) < 0.05, 'Nordic total was ' + nordic.totalScore);

        Decimal pointsSum = 0;
        for (SupplierEvaluationService.CriterionScore c : tokyo.breakdown) { pointsSum += c.points; }
        Assert.areEqual(tokyo.totalScore, pointsSum);

        Assert.isTrue(tokyo.meetsNeedDate);                      // 10 days against a need in 12 days
        Assert.isFalse(ev.eligible[2].meetsNeedDate);            // Bharat needs 25 days
        Assert.areEqual(3570.00, tokyo.estimatedCost);           // 700 units at 5.10
        Assert.isTrue(ev.recommendation.contains('Tokyo site'));
    }

    @IsTest
    static void noAlternativeWhenOnlyTheExposedSiteMakesThePart() {
        Scenario s = build(1900);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isFalse(ev.hasEligible);
        Assert.areEqual(0, ev.eligible.size());
        Assert.areEqual(1, ev.rejected.size());
        Assert.isTrue(ev.message.contains('No eligible alternative'));
        Assert.isNull(ev.recommendation);
    }

    @IsTest
    static void everyoneRejectedWhenTheShortageIsTooBig() {
        Scenario s = build(6200);                       // shortage 5000, more than any alternative can supply
        alt(s.part, 'Tokyo', 95, 'Active', 'Active', 35.1815, 136.9066, 3500, 5.10, 10, 400);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isFalse(ev.hasEligible);
        Assert.isTrue(reasons(named(ev.rejected, 'Tokyo site')).contains('capacity'));
    }

    @IsTest
    static void capacityBoundaryIsInclusive() {
        Scenario s = build(1900);                       // shortage 700
        alt(s.part, 'EdgeOk', 90, 'Active', 'Active', 35, 136, 700, 5, 10, 365);
        alt(s.part, 'EdgeLow', 90, 'Active', 'Active', 35, 137, 699, 5, 10, 365);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isNotNull(named(ev.eligible, 'EdgeOk site'));
        Assert.isNotNull(named(ev.rejected, 'EdgeLow site'));
    }

    @IsTest
    static void certificateExpiringTodayIsValidAndYesterdayIsNot() {
        Scenario s = build(1900);
        alt(s.part, 'Today', 90, 'Active', 'Active', 35, 136, 1000, 5, 10, 0);
        alt(s.part, 'Yesterday', 90, 'Active', 'Active', 35, 137, 1000, 5, 10, -1);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isNotNull(named(ev.eligible, 'Today site'));
        Assert.isTrue(reasons(named(ev.rejected, 'Yesterday site')).contains('expired'));
    }

    @IsTest
    static void aSupplierWithNoCertificateIsRejected() {
        Scenario s = build(1900);
        Account sup = DrTestData.supplier('No cert supplier', 90, 'Active');
        Supplier_Site__c site = DrTestData.site(sup, 'NoCert site', 35, 136, 'Active');
        DrTestData.supplierComponent(site, s.part, 1000, 5, 10);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isTrue(reasons(named(ev.rejected, 'NoCert site')).contains('No ISO 9001 certificate on file'));
    }

    @IsTest
    static void aPartWithNoShortageNeedsNoSourcing() {
        Scenario s = build(1000);                       // demand 1000 against net stock 1200
        addSeedLikeAlternatives(s.part);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.isFalse(ev.hasEligible);
        Assert.isTrue(ev.message.contains('No shortage'));
    }

    @IsTest
    static void weightsAreTreatedAsProportions() {
        Scenario s = build(1900);
        addSeedLikeAlternatives(s.part);
        ImpactService.analyze(s.event.Id, false);

        SupplierEvaluationService.Weights doubled = new SupplierEvaluationService.Weights();
        doubled.capacity = 50; doubled.leadTime = 40; doubled.reliability = 50; doubled.cost = 40; doubled.geography = 20;
        List<SupplierEvaluationService.ComponentEvaluation> result =
            SupplierEvaluationService.evaluateMany(s.event.Id, new Set<Id>{ s.part.Id }, doubled);

        Assert.areEqual(68.75, result[0].eligible[0].totalScore);
    }

    @IsTest
    static void costHeavyWeightsChangeTheWinner() {
        Scenario s = build(1900);
        addSeedLikeAlternatives(s.part);
        ImpactService.analyze(s.event.Id, false);

        SupplierEvaluationService.Weights costly = new SupplierEvaluationService.Weights();
        costly.capacity = 10; costly.leadTime = 10; costly.reliability = 10; costly.cost = 60; costly.geography = 10;
        List<SupplierEvaluationService.ComponentEvaluation> result =
            SupplierEvaluationService.evaluateMany(s.event.Id, new Set<Id>{ s.part.Id }, costly);

        Assert.areEqual('Bharat site', result[0].eligible[0].siteName);
    }

    @IsTest
    static void weightsThatAddUpToZeroAreRejected() {
        Scenario s = build(1900);
        SupplierEvaluationService.Weights none = new SupplierEvaluationService.Weights();
        none.capacity = 0; none.leadTime = 0; none.reliability = 0; none.cost = 0; none.geography = 0;
        try {
            SupplierEvaluationService.evaluateMany(s.event.Id, new Set<Id>{ s.part.Id }, none);
            Assert.fail('Expected exception');
        } catch (SupplierEvaluationService.EvaluationException e) {
            Assert.isTrue(e.getMessage().contains('weights'));
        }
    }

    @IsTest
    static void identicalCandidatesAreOrderedByNameEveryTime() {
        Scenario s = build(1900);
        alt(s.part, 'Twin B', 90, 'Active', 'Active', 35, 136, 1000, 5, 10, 365);
        alt(s.part, 'Twin A', 90, 'Active', 'Active', 35, 136, 1000, 5, 10, 365);

        SupplierEvaluationService.ComponentEvaluation ev = evaluate(s);

        Assert.areEqual('Twin A site', ev.eligible[0].siteName);
        Assert.areEqual('Twin B site', ev.eligible[1].siteName);
    }
}