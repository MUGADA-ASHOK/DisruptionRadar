public with sharing class CommandCenterController {

    public class Metrics {
        @AuraEnabled public Integer openDisruptions = 0;
        @AuraEnabled public Integer exposedSites = 0;
        @AuraEnabled public Decimal revenueAtRisk = 0;
        @AuraEnabled public Integer pendingApprovals = 0;
        @AuraEnabled public Integer approvedAwaitingExecution = 0;
        @AuraEnabled public Integer executed = 0;
        @AuraEnabled public List<Disruption_Event__c> recent = new List<Disruption_Event__c>();
        @AuraEnabled public List<Response_Proposal__c> pending = new List<Response_Proposal__c>();
    }

    private static final Set<String> OPEN_STATUSES = new Set<String>{ 'New', 'Under Review', 'Active' };

    @AuraEnabled
    public static Metrics getMetrics() {
        try {
            Metrics m = new Metrics();
            m.openDisruptions = [SELECT COUNT() FROM Disruption_Event__c WHERE Status__c IN :OPEN_STATUSES WITH USER_MODE];
            // Distinct sites across all open disruptions
            AggregateResult sites = [
                SELECT COUNT_DISTINCT(Supplier_Site__c) c FROM Exposure_Record__c
                WHERE Exposure_Status__c != 'Cleared' AND Disruption_Event__r.Status__c IN :OPEN_STATUSES WITH USER_MODE];
            m.exposedSites = Integer.valueOf(sites.get('c'));
            // One customer order can be hit by two disruptions: count each order once, not once per disruption
            for (AggregateResult ar : [
                SELECT Customer_Order__c o, MAX(Revenue_At_Risk__c) v FROM Impact_Order__c
                WHERE Disruption_Event__r.Status__c IN :OPEN_STATUSES WITH USER_MODE GROUP BY Customer_Order__c]) {
                m.revenueAtRisk += (Decimal) ar.get('v');
            }
            m.pendingApprovals = [SELECT COUNT() FROM Response_Proposal__c WHERE Status__c = 'Pending Approval' WITH USER_MODE];
            m.approvedAwaitingExecution = [SELECT COUNT() FROM Response_Proposal__c WHERE Status__c = 'Approved' WITH USER_MODE];
            m.executed = [SELECT COUNT() FROM Response_Proposal__c WHERE Status__c = 'Executed' WITH USER_MODE];
            m.recent = [
                SELECT Id, Name, Severity__c, Status__c, Exposed_Site_Count__c, Revenue_At_Risk__c FROM Disruption_Event__c
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 5];
            m.pending = [
                SELECT Id, Name, Disruption_Event__r.Name, Total_Cost__c, Submitted_At__c FROM Response_Proposal__c
                WHERE Status__c = 'Pending Approval' WITH USER_MODE ORDER BY Submitted_At__c LIMIT 5];
            return m;
        } catch (Exception e) {
            AuraHandledException ex = new AuraHandledException(e.getMessage());
            ex.setMessage(e.getMessage());
            throw ex;
        }
    }
}