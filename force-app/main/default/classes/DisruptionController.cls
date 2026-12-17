public with sharing class DisruptionController {

    private static final Integer MAX_ROWS = 200;

    @AuraEnabled
    public static List<Disruption_Event__c> getDisruptions(String searchTerm, String severity, String status) {
        try {
            String soql = 'SELECT Id, Name, Event_Type__c, Severity__c, Magnitude__c, Status__c, Source__c, '
                + 'Event_Time__c, Location_Description__c , Exposed_Site_Count__c, Revenue_At_Risk__c FROM Disruption_Event__c WHERE Id != null';
            Map<String, Object> binds = new Map<String, Object>();
            if (String.isNotBlank(searchTerm)) {
                soql += ' AND (Name LIKE :likeTerm OR Location_Description__c LIKE :likeTerm)';
                binds.put('likeTerm', '%' + searchTerm.trim() + '%');
            }
            if (String.isNotBlank(severity)) {
                soql += ' AND Severity__c = :severity';
                binds.put('severity', severity);
            }
            if (String.isNotBlank(status)) {
                soql += ' AND Status__c = :status';
                binds.put('status', status);
            }
            soql += ' ORDER BY Event_Time__c DESC LIMIT ' + MAX_ROWS;
            return (List<Disruption_Event__c>) Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static UsgsIngestionService.IngestionResult syncUsgs() {
        if (!FeatureManagement.checkPermission('Run_Integrations')) {
            throw toAura('You do not have permission to run integrations.');
        }
        return UsgsIngestionService.syncNow();
    }

    @AuraEnabled(cacheable=true)
    public static List<String> getAllowedStatuses(String currentStatus) {
        return DisruptionService.getAllowedStatuses(currentStatus);
    }

    @AuraEnabled
    public static void updateStatus(Id eventId, String newStatus) {
        try {
            DisruptionService.changeStatus(eventId, newStatus);
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    private static AuraHandledException toAura(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}