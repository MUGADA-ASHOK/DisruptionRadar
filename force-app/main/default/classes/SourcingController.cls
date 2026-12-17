public with sharing class SourcingController {

    /** Evaluations for every part of the disruption that has a shortage. */
    @AuraEnabled
    public static List<SupplierEvaluationService.ComponentEvaluation> getEvaluations(Id eventId) {
        try {
            return SupplierEvaluationService.evaluateAll(eventId);
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    /** Disruptions that have at least one part with a shortage, for the picker. */
    @AuraEnabled
    public static List<Disruption_Event__c> getSourcingDisruptions() {
        try {
            return [
                SELECT Id, Name, Severity__c, Shortage_Component_Count__c FROM Disruption_Event__c
                WHERE Shortage_Component_Count__c > 0 WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50
            ];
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