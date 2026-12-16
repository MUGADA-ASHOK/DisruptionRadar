public with sharing class UsgsIngestionService {

    public static final String INTEGRATION_NAME = 'USGS Earthquake Feed';
    private static final String ENDPOINT =
        'callout:USGS_Earthquake_Feed/earthquakes/feed/v1.0/summary/all_day.geojson';
    private static final Decimal DEFAULT_MIN_MAGNITUDE = 4.5;

    public class IntegrationException extends Exception {}

    public class IngestionResult {
        @AuraEnabled public String status;
        @AuraEnabled public Integer httpStatus;
        @AuraEnabled public Integer received = 0;
        @AuraEnabled public Integer created = 0;
        @AuraEnabled public Integer duplicatesSkipped = 0;
        @AuraEnabled public Integer filtered = 0;
        @AuraEnabled public Integer invalid = 0;
        @AuraEnabled public String errorMessage;
    }

    public static IngestionResult syncNow() {
        return sync(getMinMagnitude());
    }

    /**
     * Pull, parse, filter, de-duplicate and persist. Never throws to the caller:
     * every failure is captured in the result and the Integration Log.
     * NOTE: the callout must happen before any DML in this transaction, so the
     * log row is written last.
     */
    public static IngestionResult sync(Decimal minMagnitude) {
        IngestionResult result = new IngestionResult();
        Datetime startedAt = Datetime.now();
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(ENDPOINT);
            req.setMethod('GET');
            req.setTimeout(20000);
            HttpResponse res = new Http().send(req);
            result.httpStatus = res.getStatusCode();
            if (res.getStatusCode() != 200) {
                throw new IntegrationException('USGS returned HTTP ' + res.getStatusCode());
            }
            List<Disruption_Event__c> candidates = parse(res.getBody(), minMagnitude, result);
            persist(candidates, result);
            result.status = (result.invalid > 0 || result.errorMessage != null) ? 'Partial' : 'Success';
        } catch (Exception e) {
            result.status = 'Failed';
            result.errorMessage = e.getTypeName() + ': ' + e.getMessage();
        }
        writeLog(result, startedAt);
        return result;
    }

    /** Pure parsing and filtering. No DML, no SOQL. */
    @TestVisible
    private static List<Disruption_Event__c> parse(String body, Decimal minMagnitude, IngestionResult result) {
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(body);
        List<Object> features = (List<Object>) root.get('features');
        if (features == null) {
            throw new IntegrationException('Response has no "features" array.');
        }
        List<Disruption_Event__c> events = new List<Disruption_Event__c>();
        for (Object f : features) {
            result.received++;
            try {
                Map<String, Object> feature = (Map<String, Object>) f;
                Map<String, Object> props = (Map<String, Object>) feature.get('properties');
                Map<String, Object> geom = (Map<String, Object>) feature.get('geometry');
                String usgsId = (String) feature.get('id');
                Decimal mag = toDecimal(props.get('mag'));
                if (mag == null || mag < minMagnitude) {
                    result.filtered++;
                    continue;
                }
                List<Object> coords = (List<Object>) geom.get('coordinates'); // [lon, lat, depth]
                Decimal lon = toDecimal(coords[0]);
                Decimal lat = toDecimal(coords[1]);
                Long epochMs = toDecimal(props.get('time')).longValue();
                String place = (String) props.get('place');
                String name = 'M ' + mag.setScale(1) + ' - ' + (place == null ? 'Unknown location' : place);

                events.add(new Disruption_Event__c(
                    Name = name.left(80),
                    Event_Type__c = 'Earthquake',
                    Severity__c = DisruptionService.severityForMagnitude(mag),
                    Magnitude__c = mag.setScale(1),
                    Latitude__c = lat.setScale(6),
                    Longitude__c = lon.setScale(6),
                    Location_Description__c = place == null ? null : place.left(255),
                    Event_Time__c = Datetime.newInstance(epochMs),
                    Source__c = 'USGS',
                    Source_URL__c = (String) props.get('url'),
                    Status__c = 'New',
                    External_Id__c = 'USGS:' + usgsId
                ));
            } catch (Exception ex) {
                result.invalid++;
                if (result.errorMessage == null) {
                    result.errorMessage = 'Invalid feature skipped: ' + ex.getMessage();
                }
            }
        }
        return events;
    }

    /** Skips events that already exist (matched by External_Id__c). Existing records are never overwritten. */
    private static void persist(List<Disruption_Event__c> candidates, IngestionResult result) {
        // De-duplicate within the feed itself
        Map<String, Disruption_Event__c> byExtId = new Map<String, Disruption_Event__c>();
        for (Disruption_Event__c ev : candidates) {
            if (byExtId.containsKey(ev.External_Id__c)) {
                result.duplicatesSkipped++;
            } else {
                byExtId.put(ev.External_Id__c, ev);
            }
        }
        // De-duplicate against the database (one bulk query)
        for (Disruption_Event__c existing : [
            SELECT External_Id__c FROM Disruption_Event__c WHERE External_Id__c IN :byExtId.keySet()
        ]) {
            byExtId.remove(existing.External_Id__c);
            result.duplicatesSkipped++;
        }
        List<Disruption_Event__c> toInsert = byExtId.values();
        List<Database.SaveResult> saves = Database.insert(toInsert, false);
        for (Integer i = 0; i < saves.size(); i++) {
            if (saves[i].isSuccess()) {
                result.created++;
            } else {
                Database.Error err = saves[i].getErrors()[0];
                if (err.getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                    result.duplicatesSkipped++; // lost a race with another run
                } else if (result.errorMessage == null) {
                    result.errorMessage = toInsert[i].External_Id__c + ': ' + err.getMessage();
                }
            }
        }
        if (result.errorMessage != null && result.created == 0 && result.status == null) {
            // nothing saved and an error was recorded; sync() will mark this Partial
        }
    }

    private static void writeLog(IngestionResult result, Datetime startedAt) {
        try {
            insert new Integration_Log__c(
                Integration_Name__c = INTEGRATION_NAME,
                Status__c = result.status,
                Started_At__c = startedAt,
                Http_Status__c = result.httpStatus,
                Records_Received__c = result.received,
                Records_Created__c = result.created,
                Duplicates_Skipped__c = result.duplicatesSkipped,
                Records_Filtered__c = result.filtered,
                Error_Message__c = result.errorMessage == null ? null : result.errorMessage.left(5000)
            );
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Could not write Integration Log: ' + e.getMessage());
        }
    }

    private static Decimal getMinMagnitude() {
        DR_Config__mdt cfg = DR_Config__mdt.getInstance('Default');
        return (cfg != null && cfg.Min_Magnitude__c != null) ? cfg.Min_Magnitude__c : DEFAULT_MIN_MAGNITUDE;
    }

    private static Decimal toDecimal(Object value) {
        return value == null ? null : Decimal.valueOf(String.valueOf(value));
    }
}