  public with sharing class AuditService {
    public static void log(Id proposalId, String action, String fromStatus, String toStatus, String comment) {
        insert new Approval_Log__c(
            Response_Proposal__c = proposalId, Action__c = action, From_Status__c = fromStatus,
            To_Status__c = toStatus, Comment__c = comment == null ? null : comment.left(5000),
            Actor__c = UserInfo.getUserId(), Occurred_At__c = Datetime.now());
    }
}