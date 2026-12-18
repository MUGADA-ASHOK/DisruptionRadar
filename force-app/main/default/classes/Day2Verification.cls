public with sharing class Day2Verification {

    private static Integer passed = 0;
    private static Integer failed = 0;

    private static void report(Boolean ok, String label, Object expected, Object actual) {
        if (ok) { passed++; } else { failed++; }
        System.debug('VERIFY|' + (ok ? 'PASS' : 'FAIL') + '|' + label + '|expected=' + expected + '|actual=' + actual);
    }
    private static void num(String label, Decimal expected, Decimal actual) {
        report(actual != null && expected == actual, label, expected, actual);
    }
    private static void text(String label, String expected, String actual) {
        report(expected == actual, label, expected, actual);
    }

    private static Disruption_Event__c event(String name, Decimal lat, Decimal lon, String severity, String key) {
        List<Disruption_Event__c> found = [SELECT Id, Name FROM Disruption_Event__c WHERE Name = :name LIMIT 1];
        if (!found.isEmpty()) { return found[0]; }
        Disruption_Event__c ev = new Disruption_Event__c(Name = name, Event_Type__c = 'Earthquake',
            Severity__c = severity, Latitude__c = lat, Longitude__c = lon, Event_Time__c = Datetime.now().addHours(-1),
            Source__c = 'Manual', Status__c = 'New', External_Id__c = 'VERIFY:' + key);
        insert ev;
        return ev;
    }

    private static Map<String, Decimal> shortageByPart(Id eventId) {
        Map<String, Decimal> result = new Map<String, Decimal>();
        for (Impact_Record__c r : [SELECT Component__r.Name, Shortage_Qty__c FROM Impact_Record__c WHERE Disruption_Event__c = :eventId]) {
            result.put(r.Component__r.Name.left(5), r.Shortage_Qty__c);
        }
        return result;
    }

    public static void run() {
        // Day 1: seed data and configuration
        num('Seed suppliers', 7, [SELECT COUNT() FROM Account WHERE External_Id__c LIKE 'SUP-%']);
        num('Seed components', 5, [SELECT COUNT() FROM Component__c WHERE External_Id__c LIKE 'C-%']);
        num('Seed sites', 8, [SELECT COUNT() FROM Supplier_Site__c WHERE External_Id__c LIKE 'SITE-%']);
        num('Seed supplier components', 13, [SELECT COUNT() FROM Supplier_Component__c WHERE External_Id__c LIKE 'SC-%']);
        num('Seed certifications', 10, [SELECT COUNT() FROM Supplier_Certification__c WHERE External_Id__c LIKE 'CERT-%']);
        num('Seed inventory rows', 6, [SELECT COUNT() FROM Inventory_Balance__c WHERE External_Id__c LIKE 'INV-%']);
        num('Seed purchase orders', 6, [SELECT COUNT() FROM Purchase_Order__c WHERE External_Id__c LIKE 'PO-%']);
        num('Seed PO lines', 6, [SELECT COUNT() FROM Purchase_Order_Line__c WHERE External_Id__c LIKE 'POL-%']);
        num('Seed customer orders', 6, [SELECT COUNT() FROM Customer_Order__c WHERE External_Id__c LIKE 'CO-%']);
        num('Seed order lines', 11, [SELECT COUNT() FROM Customer_Order_Line__c WHERE External_Id__c LIKE 'COL-%']);
        num('No duplicate disruption External Ids', 0,
            [SELECT External_Id__c FROM Disruption_Event__c WHERE External_Id__c != null GROUP BY External_Id__c HAVING COUNT(Id) > 1].size());
        DR_Config__mdt cfg = DR_Config__mdt.getInstance('Default');
        System.debug('VERIFY|INFO|config min magnitude=' + cfg.Min_Magnitude__c + ' radii=' + cfg.Radius_Low_Km__c + '/'
            + cfg.Radius_Medium_Km__c + '/' + cfg.Radius_High_Km__c + '/' + cfg.Radius_Critical_Km__c + ' weights='
            + cfg.Weight_Capacity__c + '/' + cfg.Weight_Lead_Time__c + '/' + cfg.Weight_Reliability__c + '/'
            + cfg.Weight_Cost__c + '/' + cfg.Weight_Geography__c);

        // Phase 5: distance maths
        num('Haversine 1 degree', 111.19, HaversineService.distanceKm(0, 0, 0, 1));
        Decimal hk = HaversineService.distanceKm(24.8138, 120.9675, 22.6273, 120.3014);
        report(Math.abs(hk - 252.4) < 1.0, 'Haversine Hsinchu to Kaohsiung (about 252.4)', '252.4', hk);

        try { scenarioA(); } catch (Exception e) { report(false, 'Scenario A ran', 'no error', e.getMessage()); }
        try { scenarioB(); } catch (Exception e) { report(false, 'Scenario B ran', 'no error', e.getMessage()); }
        try { scenarioC(); } catch (Exception e) { report(false, 'Scenario C ran', 'no error', e.getMessage()); }
        System.debug('VERIFY|SUMMARY|passed=' + passed + '|failed=' + failed);
    }

    private static void scenarioA() {
        Disruption_Event__c ev = event('TEST A High Hsinchu', 24.8138, 120.9675, 'High', 'A');
        ExposureService.calculate(new Set<Id>{ ev.Id });
        num('A: second exposure run creates nothing', 0, ExposureService.calculate(new Set<Id>{ ev.Id }).created);
        num('A: exposed sites (Hsinchu and Kaohsiung)', 2,
            [SELECT COUNT() FROM Exposure_Record__c WHERE Disruption_Event__c = :ev.Id AND Exposure_Status__c != 'Cleared']);
        ImpactService.ImpactResult r = ImpactService.analyze(ev.Id, false);
        num('A: parts short', 2, r.shortageComponents);
        num('A: affected orders', 3, r.affectedOrders);
        num('A: revenue at risk (each order once)', 520000, r.revenueAtRisk);
        Map<String, Decimal> shortage = shortageByPart(ev.Id);
        num('A: C-100 shortage', 700, shortage.get('C-100'));
        num('A: C-300 shortage', 1000, shortage.get('C-300'));
        for (SupplierEvaluationService.ComponentEvaluation c : SupplierEvaluationService.evaluateAll(ev.Id)) {
            String key = c.componentName.left(5);
            if (key == 'C-100') {
                num('A: C-100 eligible suppliers', 3, c.eligible.size());
                num('A: C-100 rejected suppliers', 5, c.rejected.size());
                text('A: C-100 first', 'Tokyo Precision Nagoya', c.eligible[0].siteName);
                text('A: C-100 second', 'Nordic Gothenburg Works', c.eligible[1].siteName);
                text('A: C-100 third', 'Bharat Chennai Unit', c.eligible[2].siteName);
                num('A: C-100 top score', 68.75, c.eligible[0].totalScore);
            } else if (key == 'C-300') {
                report(!c.hasEligible, 'A: C-300 has no eligible alternative', 'no eligible', c.hasEligible ? 'has eligible' : 'no eligible');
            }
        }
    }

    private static void scenarioB() {
        Disruption_Event__c ev = event('TEST B Medium Kaohsiung', 22.6273, 120.3014, 'Medium', 'B');
        ExposureService.calculate(new Set<Id>{ ev.Id });
        num('B: exposed sites (Kaohsiung only)', 1,
            [SELECT COUNT() FROM Exposure_Record__c WHERE Disruption_Event__c = :ev.Id AND Exposure_Status__c != 'Cleared']);
        ImpactService.ImpactResult r = ImpactService.analyze(ev.Id, false);
        num('B: parts short', 1, r.shortageComponents);
        num('B: affected orders', 2, r.affectedOrders);
        num('B: revenue at risk', 340000, r.revenueAtRisk);
        Map<String, Decimal> shortage = shortageByPart(ev.Id);
        num('B: C-100 shortage (incoming supply arrives in time)', 0, shortage.get('C-100'));
        num('B: C-300 shortage', 1000, shortage.get('C-300'));
    }

    private static void scenarioC() {
        Disruption_Event__c ev = event('TEST C Critical Nagoya', 35.1815, 136.9066, 'Critical', 'C');
        ExposureService.calculate(new Set<Id>{ ev.Id });
        num('C: exposed sites (Nagoya only)', 1,
            [SELECT COUNT() FROM Exposure_Record__c WHERE Disruption_Event__c = :ev.Id AND Exposure_Status__c != 'Cleared']);
        ImpactService.ImpactResult r = ImpactService.analyze(ev.Id, false);
        num('C: parts short', 0, r.shortageComponents);
        num('C: affected orders', 0, r.affectedOrders);
        num('C: revenue at risk', 0, r.revenueAtRisk);
    }
}