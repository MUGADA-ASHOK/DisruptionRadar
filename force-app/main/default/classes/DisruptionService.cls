public with sharing class DisruptionService {

    public class DisruptionException extends Exception {}

    // Lifecycle: New -> Under Review -> Active -> Resolved. Dismissed is allowed
    // only from New or Under Review. Resolved and Dismissed are final.
    private static final Map<String, List<String>> ALLOWED_TRANSITIONS = new Map<String, List<String>>{
        'New' => new List<String>{ 'Under Review', 'Dismissed' },
        'Under Review' => new List<String>{ 'Active', 'Dismissed' },
        'Active' => new List<String>{ 'Resolved' },
        'Resolved' => new List<String>(),
        'Dismissed' => new List<String>()
    };

    /** Earthquake severity from magnitude: <5 Low, 5-5.99 Medium, 6-6.99 High, 7+ Critical. */
    public static String severityForMagnitude(Decimal magnitude) {
        if (magnitude == null) { return 'Low'; }
        if (magnitude >= 7) { return 'Critical'; }
        if (magnitude >= 6) { return 'High'; }
        if (magnitude >= 5) { return 'Medium'; }
        return 'Low';
    }

    public static List<String> getAllowedStatuses(String currentStatus) {
        List<String> next = ALLOWED_TRANSITIONS.get(currentStatus);
        return next == null ? new List<String>() : next;
    }

    /** Server-side lifecycle enforcement. The UI buttons are a convenience, not the control. */
    public static Disruption_Event__c changeStatus(Id eventId, String newStatus) {
        if (eventId == null || String.isBlank(newStatus)) {
            throw new DisruptionException('Event and new status are required.');
        }
        List<Disruption_Event__c> rows = [
            SELECT Id, Status__c FROM Disruption_Event__c WHERE Id = :eventId WITH USER_MODE LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new DisruptionException('Disruption not found or not accessible.');
        }
        Disruption_Event__c ev = rows[0];
        if (!getAllowedStatuses(ev.Status__c).contains(newStatus)) {
            throw new DisruptionException('Cannot move a disruption from ' + ev.Status__c + ' to ' + newStatus + '.');
        }
        ev.Status__c = newStatus;
        update as user ev;
        return ev;
    }
}