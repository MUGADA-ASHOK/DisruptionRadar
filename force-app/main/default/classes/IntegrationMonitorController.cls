public with sharing class IntegrationMonitorController {
    @AuraEnabled
    public static List<Integration_Log__c> getRuns() {
        try {
            return [
                SELECT Id, Name, Integration_Name__c, Status__c, Started_At__c, Http_Status__c, Records_Received__c,
                       Records_Created__c, Duplicates_Skipped__c, Records_Filtered__c, Error_Message__c
                FROM Integration_Log__c WITH USER_MODE ORDER BY Started_At__c DESC LIMIT 50];
        } catch (Exception e) {
            AuraHandledException ex = new AuraHandledException(e.getMessage());
            ex.setMessage(e.getMessage());
            throw ex;
        }
    }
}