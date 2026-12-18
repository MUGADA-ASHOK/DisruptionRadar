public with sharing class ProposalController {

    public class ActionResult {
        @AuraEnabled public Boolean ok;
        @AuraEnabled public String message;
        public ActionResult(Boolean ok, String message) { this.ok = ok; this.message = message; }
    }

    private static Boolean allowed(String permissionName) { return FeatureManagement.checkPermission(permissionName); }

    private static ActionResult denied(Id proposalId, String attempt, String permissionName) {
        if (proposalId != null) {
            AuditService.log(proposalId, 'Blocked Attempt', null, null, attempt + ' blocked: missing ' + permissionName + ' permission.');
        }
        return new ActionResult(false, 'You do not have the ' + permissionName + ' permission.');
    }

    @AuraEnabled
    public static ActionResult generate(Id eventId) {
        if (!allowed('Run_Analysis')) { return denied(null, 'Generate', 'Run_Analysis'); }
        try {
            return new ActionResult(true, ProposalService.generate(eventId).message);
        } catch (Exception e) {
            return new ActionResult(false, e.getMessage());
        }
    }

    @AuraEnabled
    public static ActionResult submit(Id proposalId) {
        if (!allowed('Run_Analysis')) { return denied(proposalId, 'Submit', 'Run_Analysis'); }
        try {
            ProposalWorkflowService.submit(proposalId);
            return new ActionResult(true, 'Submitted. See the status for the validation result.');
        } catch (Exception e) {
            return new ActionResult(false, e.getMessage());
        }
    }

    @AuraEnabled
    public static ActionResult decide(Id proposalId, String decision, String comment) {
        if (!allowed('Approve_Proposals')) { return denied(proposalId, decision, 'Approve_Proposals'); }
        try {
            ProposalWorkflowService.decide(proposalId, decision, comment);
            return new ActionResult(true, 'Decision recorded: ' + decision + '.');
        } catch (Exception e) {
            return new ActionResult(false, e.getMessage());
        }
    }

    @AuraEnabled
    public static ActionResult execute(Id proposalId) {
        if (!allowed('Execute_Proposals')) { return denied(proposalId, 'Execution', 'Execute_Proposals'); }
        try {
            ProposalWorkflowService.Outcome o = ProposalWorkflowService.execute(proposalId);
            return new ActionResult(o.ok, o.message);
        } catch (Exception e) {
            return new ActionResult(false, e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Response_Proposal__c> getProposals(String mode) {
        try {
            if (mode == 'approvals') {
                return [
                    SELECT Id, Name, Status__c, Disruption_Event__r.Name, Total_Cost__c, Line_Count__c, Submitted_By__r.Name,
                           Submitted_At__c, Summary__c, Last_Message__c
                    FROM Response_Proposal__c
                    WHERE Status__c IN ('Pending Approval', 'Approved', 'Execution in Progress', 'Execution Failed')
                    WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 100];
            }
            return [
                SELECT Id, Name, Status__c, Disruption_Event__r.Name, Total_Cost__c, Line_Count__c, Submitted_By__r.Name,
                       Submitted_At__c, Summary__c, Last_Message__c
                FROM Response_Proposal__c WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 100];
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Response_Proposal_Line__c> getLines(Id proposalId) {
        try {
            return [
                SELECT Id, Component__r.Name, Supplier_Site__r.Name, Required_Qty__c, Proposed_Qty__c, Unit_Cost__c,
                       Line_Total_Cost__c, Lead_Time_Days__c, Score__c, Explanation__c, Created_PO__r.Name
                FROM Response_Proposal_Line__c WHERE Response_Proposal__c = :proposalId
                WITH USER_MODE ORDER BY Component__r.Name];
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    /** One proposal's trail, or the latest 100 entries when no proposal is given. */
    @AuraEnabled
    public static List<Approval_Log__c> getLog(Id proposalId) {
        try {
            if (proposalId != null) {
                return [
                    SELECT Id, Action__c, From_Status__c, To_Status__c, Comment__c, Actor__r.Name, Occurred_At__c,
                           Response_Proposal__r.Name
                    FROM Approval_Log__c WHERE Response_Proposal__c = :proposalId
                    WITH USER_MODE ORDER BY Occurred_At__c DESC, CreatedDate DESC];
            }
            return [
                SELECT Id, Action__c, From_Status__c, To_Status__c, Comment__c, Actor__r.Name, Occurred_At__c,
                       Response_Proposal__r.Name
                FROM Approval_Log__c WITH USER_MODE ORDER BY Occurred_At__c DESC, CreatedDate DESC LIMIT 100];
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