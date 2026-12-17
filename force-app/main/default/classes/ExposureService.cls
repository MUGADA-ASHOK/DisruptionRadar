public with sharing class ExposureService {

    public static final String POTENTIAL = 'Potential Exposure';
    public static final String CONFIRMED = 'Confirmed Disruption';
    public static final String CLEARED = 'Cleared';

    public class ExposureException extends Exception {}

    public class ExposureResult {
        @AuraEnabled public Integer disruptionsChecked = 0;
        @AuraEnabled public Integer disruptionsSkipped = 0;
        @AuraEnabled public Integer sitesChecked = 0;
        @AuraEnabled public Integer withinRadius = 0;
        @AuraEnabled public Integer created = 0;
        @AuraEnabled public Integer alreadyExisting = 0;
        @AuraEnabled public String message;
    }

    // Potential can become Confirmed or Cleared. Confirmed can become Cleared. Cleared is final.
    private static final Map<String, List<String>> ALLOWED_MOVES = new Map<String, List<String>>{
        'Potential Exposure' => new List<String>{ 'Confirmed Disruption', 'Cleared' },
        'Confirmed Disruption' => new List<String>{ 'Cleared' },
        'Cleared' => new List<String>()
    };

    public static List<String> allowedMoves(String currentStatus) {
        List<String> moves = ALLOWED_MOVES.get(currentStatus);
        return moves == null ? new List<String>() : moves;
    }

    /** Radius in km per severity, from DR Config, with safe fallbacks. */
    public static Map<String, Decimal> radiusFromConfig() {
        Map<String, Decimal> radius = new Map<String, Decimal>{
            'Low' => 100, 'Medium' => 250, 'High' => 500, 'Critical' => 1000
        };
        DR_Config__mdt cfg = DR_Config__mdt.getInstance('Default');
        if (cfg != null) {
            if (cfg.Radius_Low_Km__c != null) { radius.put('Low', cfg.Radius_Low_Km__c); }
            if (cfg.Radius_Medium_Km__c != null) { radius.put('Medium', cfg.Radius_Medium_Km__c); }
            if (cfg.Radius_High_Km__c != null) { radius.put('High', cfg.Radius_High_Km__c); }
            if (cfg.Radius_Critical_Km__c != null) { radius.put('Critical', cfg.Radius_Critical_Km__c); }
        }
        return radius;
    }

    public static ExposureResult calculate(Set<Id> eventIds) {
        return calculate(eventIds, radiusFromConfig());
    }

    /**
     * Bulk-safe: three queries in total, however many disruptions or sites there are.
     * A site is exposed when its distance is less than or equal to the radius.
     * Existing records are never changed, so a confirmed or cleared decision is never undone.
     */
    public static ExposureResult calculate(Set<Id> eventIds, Map<String, Decimal> radiusBySeverity) {
        ExposureResult result = new ExposureResult();
        if (eventIds == null || eventIds.isEmpty()) {
            result.message = 'No disruption was selected.';
            return result;
        }
        List<Disruption_Event__c> events = [
            SELECT Id, Latitude__c, Longitude__c, Severity__c, Status__c
            FROM Disruption_Event__c WHERE Id IN :eventIds WITH USER_MODE
        ];
        List<Supplier_Site__c> sites = [
            SELECT Id, Latitude__c, Longitude__c FROM Supplier_Site__c
            WHERE Status__c = 'Active' WITH USER_MODE
        ];
        Set<String> existingKeys = new Set<String>();
        for (Exposure_Record__c rec : [
            SELECT Unique_Key__c FROM Exposure_Record__c
            WHERE Disruption_Event__c IN :eventIds WITH USER_MODE
        ]) {
            existingKeys.add(rec.Unique_Key__c);
        }

        List<Exposure_Record__c> toInsert = new List<Exposure_Record__c>();
        Datetime now = Datetime.now();
        for (Disruption_Event__c ev : events) {
            Decimal radius = radiusBySeverity.get(ev.Severity__c);
            if (ev.Status__c == 'Dismissed' || ev.Status__c == 'Resolved' || radius == null) {
                result.disruptionsSkipped++;
                continue;
            }
            result.disruptionsChecked++;
            for (Supplier_Site__c site : sites) {
                result.sitesChecked++;
                Decimal km = HaversineService.distanceKm(
                    ev.Latitude__c, ev.Longitude__c, site.Latitude__c, site.Longitude__c);
                if (km > radius) { continue; }
                result.withinRadius++;
                String key = String.valueOf(ev.Id) + '|' + String.valueOf(site.Id);
                if (existingKeys.contains(key)) {
                    result.alreadyExisting++;
                    continue;
                }
                existingKeys.add(key);
                toInsert.add(new Exposure_Record__c(
                    Disruption_Event__c = ev.Id, Supplier_Site__c = site.Id,
                    Distance_Km__c = km, Radius_Km_Used__c = radius,
                    Exposure_Status__c = POTENTIAL, Unique_Key__c = key, Calculated_At__c = now));
            }
        }

        // Derived data is written in system mode on purpose. Callers are authorised by a custom permission.
        List<Database.SaveResult> saves = Database.insert(toInsert, false);
        for (Integer i = 0; i < saves.size(); i++) {
            if (saves[i].isSuccess()) {
                result.created++;
            } else if (saves[i].getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                result.alreadyExisting++;
            } else if (result.message == null) {
                result.message = 'Some records were not saved: ' + saves[i].getErrors()[0].getMessage();
            }
        }
        if (result.message == null) {
            result.message = result.disruptionsChecked == 0
                ? 'Nothing to analyse: the disruption is Dismissed or Resolved, or its severity has no radius.'
                : result.created + ' new exposure record(s). ' + result.alreadyExisting + ' already existed.';
        }
        return result;
    }

        /** A person confirms or clears a site. A short reason is required for the audit trail. */
    public static Exposure_Record__c changeStatus(Id exposureId, String newStatus, String note) {
        if (exposureId == null || String.isBlank(newStatus)) {
            throw new ExposureException('The exposure record and the new status are required.');
        }
        if (String.isBlank(note) || note.trim().length() < 5) {
            throw new ExposureException('Please give a short reason (at least 5 characters).');
        }
        if (!Schema.SObjectType.Exposure_Record__c.isAccessible()) {
            throw new ExposureException('You cannot see this exposure record.');
        }
        // System-mode read on purpose: the controller has already checked Confirm_Disruption
        List<Exposure_Record__c> rows = [
            SELECT Id, Exposure_Status__c FROM Exposure_Record__c WHERE Id = :exposureId LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new ExposureException('Exposure record not found.');
        }
        Exposure_Record__c rec = rows[0];
        if (!allowedMoves(rec.Exposure_Status__c).contains(newStatus)) {
            throw new ExposureException('Cannot move an exposure from ' + rec.Exposure_Status__c + ' to ' + newStatus + '.');
        }
        String cleanNote = note.trim().left(255);
        update new Exposure_Record__c(Id = rec.Id, Exposure_Status__c = newStatus, Status_Note__c = cleanNote);
        rec.Exposure_Status__c = newStatus;
        rec.Status_Note__c = cleanNote;
        return rec;
    }
}