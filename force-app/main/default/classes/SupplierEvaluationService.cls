public with sharing class SupplierEvaluationService {

    public class EvaluationException extends Exception {}

    /** Raw weights. They are treated as proportions of their total. */
    public class Weights {
        public Decimal capacity = 25;
        public Decimal leadTime = 20;
        public Decimal reliability = 25;
        public Decimal cost = 20;
        public Decimal geography = 10;
        public Decimal total() { return capacity + leadTime + reliability + cost + geography; }
    }

    public class CriterionScore {
        @AuraEnabled public String criterion;
        @AuraEnabled public String rawValue;
        @AuraEnabled public Decimal score;
        @AuraEnabled public Decimal weightPercent;
        @AuraEnabled public Decimal points;
    }

    public class Candidate implements Comparable {
        @AuraEnabled public Id supplierComponentId;
        @AuraEnabled public Id siteId;
        @AuraEnabled public String siteName;
        @AuraEnabled public String supplierName;
        @AuraEnabled public String city;
        @AuraEnabled public Decimal availableCapacity;
        @AuraEnabled public Decimal unitCost;
        @AuraEnabled public Decimal leadTimeDays;
        @AuraEnabled public Decimal reliability;
        @AuraEnabled public Decimal distanceKm;
        @AuraEnabled public Decimal estimatedCost;
        @AuraEnabled public Boolean meetsNeedDate = true;
        @AuraEnabled public Boolean eligible = false;
        @AuraEnabled public List<String> rejectionReasons = new List<String>();
        @AuraEnabled public List<CriterionScore> breakdown = new List<CriterionScore>();
        @AuraEnabled public Decimal totalScore = 0;
        @AuraEnabled public Integer rank;
        public Id supplierId;
        public String supplierStatus;
        public String siteStatus;

        public Integer compareTo(Object other) {
            Candidate o = (Candidate) other;
            if (totalScore != o.totalScore) { return totalScore > o.totalScore ? -1 : 1; }
            if (reliability != o.reliability) { return reliability > o.reliability ? -1 : 1; }
            if (unitCost != o.unitCost) { return unitCost < o.unitCost ? -1 : 1; }
            return siteName < o.siteName ? -1 : (siteName > o.siteName ? 1 : 0);
        }
    }

    public class ComponentEvaluation {
        @AuraEnabled public Id componentId;
        @AuraEnabled public String componentName;
        @AuraEnabled public String requiredCertification;
        @AuraEnabled public Decimal requiredQty;
        @AuraEnabled public Date earliestNeedDate;
        @AuraEnabled public Boolean hasEligible = false;
        @AuraEnabled public String recommendation;
        @AuraEnabled public String message;
        @AuraEnabled public List<Candidate> eligible = new List<Candidate>();
        @AuraEnabled public List<Candidate> rejected = new List<Candidate>();
    }

    private static Decimal nz(Decimal value) { return value == null ? 0 : value; }

    public static Weights weightsFromConfig() {
        Weights w = new Weights();
        DR_Config__mdt cfg = DR_Config__mdt.getInstance('Default');
        if (cfg != null) {
            if (cfg.Weight_Capacity__c != null) { w.capacity = cfg.Weight_Capacity__c; }
            if (cfg.Weight_Lead_Time__c != null) { w.leadTime = cfg.Weight_Lead_Time__c; }
            if (cfg.Weight_Reliability__c != null) { w.reliability = cfg.Weight_Reliability__c; }
            if (cfg.Weight_Cost__c != null) { w.cost = cfg.Weight_Cost__c; }
            if (cfg.Weight_Geography__c != null) { w.geography = cfg.Weight_Geography__c; }
        }
        return w;
    }

    /** Every part of the disruption that has a shortage. */
    public static List<ComponentEvaluation> evaluateAll(Id eventId) {
        Set<Id> partIds = new Set<Id>();
        for (Impact_Record__c r : [
            SELECT Component__c FROM Impact_Record__c
            WHERE Disruption_Event__c = :eventId AND Shortage_Qty__c > 0 WITH USER_MODE
        ]) {
            partIds.add(r.Component__c);
        }
        return evaluateMany(eventId, partIds, weightsFromConfig());
    }

    public static ComponentEvaluation evaluate(Id eventId, Id componentId) {
        return evaluateMany(eventId, new Set<Id>{ componentId }, weightsFromConfig())[0];
    }

    /** Bulk-safe: five queries in total, however many parts and candidates there are. */
    public static List<ComponentEvaluation> evaluateMany(Id eventId, Set<Id> partIds, Weights weights) {
        List<ComponentEvaluation> results = new List<ComponentEvaluation>();
        if (partIds == null || partIds.isEmpty()) { return results; }
        Decimal weightTotal = weights.total();
        if (weightTotal <= 0) {
            throw new EvaluationException('The score weights must add up to more than zero.');
        }

        List<Disruption_Event__c> found = [
            SELECT Id, Latitude__c, Longitude__c FROM Disruption_Event__c WHERE Id = :eventId WITH USER_MODE LIMIT 1
        ];
        if (found.isEmpty()) { throw new EvaluationException('Disruption not found or not accessible.'); }
        Disruption_Event__c disruption = found[0];

        Map<Id, Impact_Record__c> impacts = new Map<Id, Impact_Record__c>();
        for (Impact_Record__c r : [
            SELECT Component__c, Component__r.Name, Component__r.Required_Certification__c,
                   Shortage_Qty__c, Earliest_Shortage_Date__c, Scope__c
            FROM Impact_Record__c WHERE Disruption_Event__c = :eventId AND Component__c IN :partIds WITH USER_MODE
        ]) {
            impacts.put(r.Component__c, r);
        }

        Set<Id> exposedAny = new Set<Id>();
        Set<Id> exposedConfirmed = new Set<Id>();
        for (Exposure_Record__c e : [
            SELECT Supplier_Site__c, Exposure_Status__c FROM Exposure_Record__c
            WHERE Disruption_Event__c = :eventId AND Exposure_Status__c != 'Cleared' WITH USER_MODE
        ]) {
            exposedAny.add(e.Supplier_Site__c);
            if (e.Exposure_Status__c == ExposureService.CONFIRMED) { exposedConfirmed.add(e.Supplier_Site__c); }
        }

        Set<Id> shortageParts = new Set<Id>();
        Set<String> certNames = new Set<String>();
        for (Impact_Record__c r : impacts.values()) {
            if (nz(r.Shortage_Qty__c) > 0) { shortageParts.add(r.Component__c); }
            String cert = r.Component__r.Required_Certification__c;
            if (cert != null && cert != 'None') { certNames.add(cert); }
        }

        List<Supplier_Component__c> rows = [
            SELECT Id, Component__c, Available_Capacity__c, Unit_Cost__c, Lead_Time_Days__c, Supplier_Site__c,
                   Supplier_Site__r.Name, Supplier_Site__r.City__c, Supplier_Site__r.Status__c,
                   Supplier_Site__r.Latitude__c, Supplier_Site__r.Longitude__c, Supplier_Site__r.Supplier__c,
                   Supplier_Site__r.Supplier__r.Name, Supplier_Site__r.Supplier__r.Supplier_Status__c,
                   Supplier_Site__r.Supplier__r.Reliability_Score__c
            FROM Supplier_Component__c WHERE Component__c IN :shortageParts WITH USER_MODE
        ];
        Set<Id> supplierIds = new Set<Id>();
        for (Supplier_Component__c row : rows) { supplierIds.add(row.Supplier_Site__r.Supplier__c); }

        // Best certificate per supplier and certification name: the one that expires last
        Map<String, Supplier_Certification__c> bestCert = new Map<String, Supplier_Certification__c>();
        for (Supplier_Certification__c c : [
            SELECT Supplier__c, Certification_Name__c, Valid_From__c, Expiry_Date__c FROM Supplier_Certification__c
            WHERE Supplier__c IN :supplierIds AND Certification_Name__c IN :certNames WITH USER_MODE
        ]) {
            String k = String.valueOf(c.Supplier__c) + '|' + c.Certification_Name__c;
            Supplier_Certification__c current = bestCert.get(k);
            if (current == null || c.Expiry_Date__c > current.Expiry_Date__c) { bestCert.put(k, c); }
        }

        Map<Id, List<Candidate>> byPart = new Map<Id, List<Candidate>>();
        for (Supplier_Component__c row : rows) {
            Candidate c = new Candidate();
            c.supplierComponentId = row.Id;
            c.siteId = row.Supplier_Site__c;
            c.siteName = row.Supplier_Site__r.Name;
            c.city = row.Supplier_Site__r.City__c;
            c.supplierId = row.Supplier_Site__r.Supplier__c;
            c.supplierName = row.Supplier_Site__r.Supplier__r.Name;
            c.supplierStatus = row.Supplier_Site__r.Supplier__r.Supplier_Status__c;
            c.siteStatus = row.Supplier_Site__r.Status__c;
            c.availableCapacity = nz(row.Available_Capacity__c);
            c.unitCost = nz(row.Unit_Cost__c);
            c.leadTimeDays = nz(row.Lead_Time_Days__c);
            c.reliability = nz(row.Supplier_Site__r.Supplier__r.Reliability_Score__c);
            c.distanceKm = HaversineService.distanceKm(disruption.Latitude__c, disruption.Longitude__c,
                row.Supplier_Site__r.Latitude__c, row.Supplier_Site__r.Longitude__c);
            if (!byPart.containsKey(row.Component__c)) { byPart.put(row.Component__c, new List<Candidate>()); }
            byPart.get(row.Component__c).add(c);
        }

        for (Id partId : partIds) {
            ComponentEvaluation ev = new ComponentEvaluation();
            ev.componentId = partId;
            Impact_Record__c impact = impacts.get(partId);
            if (impact == null) {
                ev.message = 'No impact result for this part. Run the impact analysis first.';
                results.add(ev);
                continue;
            }
            ev.componentName = impact.Component__r.Name;
            ev.requiredCertification = impact.Component__r.Required_Certification__c;
            ev.requiredQty = nz(impact.Shortage_Qty__c);
            ev.earliestNeedDate = impact.Earliest_Shortage_Date__c;
            if (ev.requiredQty <= 0) {
                ev.message = 'No shortage for this part, so nothing needs sourcing.';
                results.add(ev);
                continue;
            }
            Set<Id> zone = (impact.Scope__c == 'Confirmed only') ? exposedConfirmed : exposedAny;
            List<Candidate> candidates = byPart.containsKey(partId) ? byPart.get(partId) : new List<Candidate>();
            List<Candidate> passed = new List<Candidate>();
            for (Candidate c : candidates) {
                applyFilters(c, ev, zone, bestCert);
                if (c.eligible) { passed.add(c); } else { ev.rejected.add(c); }
            }
            score(passed, weights, weightTotal, ev);
            passed.sort();
            for (Integer i = 0; i < passed.size(); i++) { passed[i].rank = i + 1; }
            ev.eligible = passed;
            ev.hasEligible = !passed.isEmpty();
            ev.message = describe(ev, candidates.size());
            if (ev.hasEligible) { ev.recommendation = recommend(ev.eligible[0], ev); }
            results.add(ev);
        }
        return results;
    }

    private static void applyFilters(Candidate c, ComponentEvaluation ev, Set<Id> zone,
            Map<String, Supplier_Certification__c> bestCert) {
        Date today = Date.today();
        if (c.supplierStatus != 'Active') { c.rejectionReasons.add('Supplier is ' + c.supplierStatus); }
        if (c.siteStatus != 'Active') { c.rejectionReasons.add('Site is ' + c.siteStatus); }
        if (zone.contains(c.siteId)) {
            c.rejectionReasons.add('Site is inside the disruption zone (' + c.distanceKm + ' km from the event)');
        }
        String cert = ev.requiredCertification;
        if (cert != null && cert != 'None') {
            Supplier_Certification__c held = bestCert.get(String.valueOf(c.supplierId) + '|' + cert);
            if (held == null) {
                c.rejectionReasons.add('No ' + cert + ' certificate on file');
            } else if (held.Expiry_Date__c < today) {
                c.rejectionReasons.add(cert + ' certificate expired on ' + held.Expiry_Date__c.format());
            } else if (held.Valid_From__c != null && held.Valid_From__c > today) {
                c.rejectionReasons.add(cert + ' certificate is only valid from ' + held.Valid_From__c.format());
            }
        }
        if (c.availableCapacity < ev.requiredQty) {
            c.rejectionReasons.add('Available capacity ' + c.availableCapacity.format()
                + ' is below the required ' + ev.requiredQty.format());
        }
        c.eligible = c.rejectionReasons.isEmpty();
        c.estimatedCost = (ev.requiredQty * c.unitCost).setScale(2);
        c.meetsNeedDate = ev.earliestNeedDate == null
            || Date.today().addDays(c.leadTimeDays.intValue()) <= ev.earliestNeedDate;
    }

    private static Decimal minMax(Decimal value, Decimal low, Decimal high, Boolean higherIsBetter) {
        if (high == low) { return 100; }
        Decimal span = high - low;
        Decimal share = higherIsBetter ? (value - low) / span : (high - value) / span;
        return (share * 100).setScale(2);
    }

    private static CriterionScore criterion(String name, String raw, Decimal score, Decimal weight, Decimal weightTotal) {
        CriterionScore s = new CriterionScore();
        s.criterion = name;
        s.rawValue = raw;
        s.score = score.setScale(2);
        s.weightPercent = (weight * 100 / weightTotal).setScale(2);
        s.points = (s.weightPercent * s.score / 100).setScale(2);
        return s;
    }

    private static void score(List<Candidate> candidates, Weights w, Decimal weightTotal, ComponentEvaluation ev) {
    if (candidates.isEmpty()) { return; }
    Decimal lowCap = candidates[0].availableCapacity, highCap = candidates[0].availableCapacity;
    Decimal lowLead = candidates[0].leadTimeDays, highLead = candidates[0].leadTimeDays;
    Decimal lowCost = candidates[0].unitCost, highCost = candidates[0].unitCost;
    Decimal lowDist = candidates[0].distanceKm, highDist = candidates[0].distanceKm;
    for (Candidate c : candidates) {
        lowCap = Math.min(lowCap, c.availableCapacity);   highCap = Math.max(highCap, c.availableCapacity);
        lowLead = Math.min(lowLead, c.leadTimeDays);      highLead = Math.max(highLead, c.leadTimeDays);
        lowCost = Math.min(lowCost, c.unitCost);          highCost = Math.max(highCost, c.unitCost);
        lowDist = Math.min(lowDist, c.distanceKm);        highDist = Math.max(highDist, c.distanceKm);
    }
    for (Candidate c : candidates) {
        Decimal reliabilityScore = Math.max(0, Math.min(100, c.reliability));
        c.breakdown.add(criterion('Capacity', c.availableCapacity.format() + ' units',
            minMax(c.availableCapacity, lowCap, highCap, true), w.capacity, weightTotal));
        c.breakdown.add(criterion('Lead time', c.leadTimeDays.format() + ' days',
            minMax(c.leadTimeDays, lowLead, highLead, false), w.leadTime, weightTotal));
        c.breakdown.add(criterion('Reliability', c.reliability + ' of 100',
            reliabilityScore, w.reliability, weightTotal));
        c.breakdown.add(criterion('Cost', c.unitCost.setScale(2) + ' per unit',
            minMax(c.unitCost, lowCost, highCost, false), w.cost, weightTotal));
        c.breakdown.add(criterion('Geography', c.distanceKm + ' km from the event',
            minMax(c.distanceKm, lowDist, highDist, true), w.geography, weightTotal));
        Decimal total = 0;
        for (CriterionScore s : c.breakdown) { total += s.points; }
        c.totalScore = total.setScale(2);
    }
}

    private static String describe(ComponentEvaluation ev, Integer candidateCount) {
        if (ev.hasEligible) {
            return ev.eligible.size() + ' eligible and ' + ev.rejected.size() + ' rejected of ' + candidateCount + ' candidate site(s).';
        }
        if (candidateCount == 0) {
            return 'No site is set up to make this part, so there is no alternative.';
        }
        return 'No eligible alternative supplier. All ' + candidateCount + ' candidate site(s) were rejected. See the reasons.';
    }

    /** A factual summary built from the scores. Nothing here is invented. */
    private static String recommend(Candidate top, ComponentEvaluation ev) {
        CriterionScore best = top.breakdown[0];
        CriterionScore worst = top.breakdown[0];
        for (CriterionScore s : top.breakdown) {
            if (s.score > best.score) { best = s; }
            if (s.score < worst.score) { worst = s; }
        }
        String text = 'Recommended: ' + top.siteName + ' (' + top.supplierName + '), score ' + top.totalScore
            + ' out of 100. Strongest criterion: ' + best.criterion + ' (' + best.score + '). Weakest: '
            + worst.criterion + ' (' + worst.score + '). Estimated cost for ' + ev.requiredQty.format()
            + ' units: ' + top.estimatedCost.format() + '.';
        if (!top.meetsNeedDate) {
            text += ' Note: its lead time of ' + top.leadTimeDays + ' days does not meet the earliest need date.';
        }
        return text;
    }
}