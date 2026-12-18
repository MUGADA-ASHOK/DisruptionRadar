public with sharing class ProposalWorkflowService {

    public class WorkflowException extends Exception {}

    public class Outcome {
        public Boolean ok;
        public String message;
        public Outcome(Boolean ok, String message) { this.ok = ok; this.message = message; }
    }

    private static final Set<String> CLOSED = new Set<String>{ 'Rejected', 'Executed', 'Execution Failed' };
    private static final Set<String> DECISIONS = new Set<String>{ 'Approved', 'Rejected', 'Requires Changes' };

    /** Locks the row, so two people acting at the same moment are processed one after the other. */
    private static Response_Proposal__c lock(Id proposalId) {
        List<Response_Proposal__c> rows = [
            SELECT Id, Name, Status__c, Disruption_Event__c, Submitted_By__c, Open_Key__c
            FROM Response_Proposal__c WHERE Id = :proposalId FOR UPDATE];
        if (rows.isEmpty()) { throw new WorkflowException('Proposal not found.'); }
        return rows[0];
    }

    /** Records the refused attempt, then refuses. The caller catches the exception, so the log row is kept. */
    private static void blocked(Response_Proposal__c p, String attempt, String reason) {
        AuditService.log(p.Id, 'Blocked Attempt', p.Status__c, p.Status__c, attempt + ' blocked: ' + reason);
        throw new WorkflowException(reason);
    }

    private static void move(Response_Proposal__c p, String toStatus, String action, String comment) {
        String fromStatus = p.Status__c;
        p.Status__c = toStatus;
        p.Open_Key__c = CLOSED.contains(toStatus) ? null : String.valueOf(p.Disruption_Event__c);
        update p;
        AuditService.log(p.Id, action, fromStatus, toStatus, comment);
    }

    public static void submit(Id proposalId) {
        Response_Proposal__c p = lock(proposalId);
        if (p.Status__c != 'Draft' && p.Status__c != 'Requires Changes') {
            blocked(p, 'Submit', 'Only a Draft or Requires Changes proposal can be submitted. This one is ' + p.Status__c + '.');
        }
        p.Submitted_By__c = UserInfo.getUserId();
        p.Submitted_At__c = Datetime.now();
        move(p, 'Pending Validation', 'Submitted', 'Submitted for validation.');
        List<String> problems = ProposalService.validate(p.Id);
        if (problems.isEmpty()) {
            p.Last_Message__c = 'Validation passed.';
            move(p, 'Pending Approval', 'Validated', 'All checks passed.');
        } else {
            String text = String.join(problems, ' | ');
            p.Last_Message__c = ('Validation failed: ' + text).left(255);
            move(p, 'Requires Changes', 'Validation Failed', text);
        }
    }

    public static void decide(Id proposalId, String decision, String comment) {
        if (!DECISIONS.contains(decision)) { throw new WorkflowException('Unknown decision.'); }
        Response_Proposal__c p = lock(proposalId);
        if (p.Status__c != 'Pending Approval') {
            blocked(p, decision, 'This proposal is ' + p.Status__c + ', not Pending Approval.');
        }
        if (decision == 'Approved' && p.Submitted_By__c == UserInfo.getUserId()) {
            blocked(p, 'Approval', 'You cannot approve a proposal that you submitted yourself.');
        }
        if (decision != 'Approved' && (String.isBlank(comment) || comment.trim().length() < 5)) {
            throw new WorkflowException('Please give a reason (at least 5 characters).');
        }
        p.Decided_By__c = UserInfo.getUserId();
        p.Decided_At__c = Datetime.now();
        p.Decision_Comment__c = comment == null ? null : comment.left(255);
        String action = decision == 'Approved' ? 'Approved' : (decision == 'Rejected' ? 'Rejected' : 'Changes Requested');
        move(p, decision, action, comment);
    }

    public static Outcome execute(Id proposalId) {
        Response_Proposal__c p = lock(proposalId);
        if (p.Status__c != 'Approved') {
            blocked(p, 'Execution', 'This proposal is ' + p.Status__c
                + '. Only an Approved proposal can be executed, and only once.');
        }
        move(p, 'Execution in Progress', 'Execution Started', 'Revalidating supplier, capacity and quantities.');

        List<String> problems = ProposalService.validate(p.Id);
        if (!problems.isEmpty()) {
            String text = String.join(problems, ' | ');
            p.Last_Message__c = ('Revalidation failed: ' + text).left(255);
            move(p, 'Execution Failed', 'Execution Failed', 'Revalidation failed: ' + text);
            return new Outcome(false, p.Last_Message__c);
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Integer orders = createPurchaseOrders(p);
            p.Executed_At__c = Datetime.now();
            p.Last_Message__c = orders + ' purchase order(s) created and supplier capacity reserved.';
            move(p, 'Executed', 'Executed', p.Last_Message__c);
            return new Outcome(true, p.Last_Message__c);
        } catch (Exception e) {
            Database.rollback(sp);   // nothing half-done survives
            String text = ('Execution failed and was rolled back: ' + e.getMessage()).left(255);
            update new Response_Proposal__c(Id = p.Id, Status__c = 'Execution Failed', Open_Key__c = null, Last_Message__c = text);
            AuditService.log(p.Id, 'Execution Failed', 'Execution in Progress', 'Execution Failed', text);
            return new Outcome(false, text);
        }
    }

    /** One purchase order per supplier site. Reserves capacity. A unique External Id stops duplicates in the database. */
    private static Integer createPurchaseOrders(Response_Proposal__c p) {
        List<Response_Proposal_Line__c> lines = [
            SELECT Id, Component__c, Supplier_Site__c, Supplier_Component__c, Proposed_Qty__c, Unit_Cost__c,
                   Lead_Time_Days__c, Created_PO__c
            FROM Response_Proposal_Line__c WHERE Response_Proposal__c = :p.Id];
        Map<Id, Decimal> leadBySite = new Map<Id, Decimal>();
        Set<Id> supplierComponents = new Set<Id>();
        for (Response_Proposal_Line__c l : lines) {
            if (l.Created_PO__c != null) { throw new WorkflowException('A line was already executed.'); }
            Decimal lead = l.Lead_Time_Days__c == null ? 0 : l.Lead_Time_Days__c;
            if (!leadBySite.containsKey(l.Supplier_Site__c) || lead > leadBySite.get(l.Supplier_Site__c)) {
                leadBySite.put(l.Supplier_Site__c, lead);
            }
            supplierComponents.add(l.Supplier_Component__c);
        }
        Map<Id, Supplier_Component__c> capacity = new Map<Id, Supplier_Component__c>([
            SELECT Id, Available_Capacity__c FROM Supplier_Component__c WHERE Id IN :supplierComponents FOR UPDATE]);
        for (Response_Proposal_Line__c l : lines) {
            Supplier_Component__c sc = capacity.get(l.Supplier_Component__c);
            if (sc.Available_Capacity__c < l.Proposed_Qty__c) { throw new WorkflowException('Capacity changed during execution.'); }
            sc.Available_Capacity__c = sc.Available_Capacity__c - l.Proposed_Qty__c;
        }
        update capacity.values();

        List<Purchase_Order__c> orders = new List<Purchase_Order__c>();
        for (Id siteId : leadBySite.keySet()) {
            orders.add(new Purchase_Order__c(Name = p.Name + '-' + (orders.size() + 1),
                External_Id__c = 'PROP:' + p.Id + '|' + siteId, Supplier_Site__c = siteId, Status__c = 'Open',
                Expected_Delivery_Date__c = Date.today().addDays(leadBySite.get(siteId).intValue())));
        }
        insert orders;
        Map<Id, Id> orderBySite = new Map<Id, Id>();
        for (Purchase_Order__c o : orders) { orderBySite.put(o.Supplier_Site__c, o.Id); }
        List<Purchase_Order_Line__c> orderLines = new List<Purchase_Order_Line__c>();
        for (Response_Proposal_Line__c l : lines) {
            orderLines.add(new Purchase_Order_Line__c(Purchase_Order__c = orderBySite.get(l.Supplier_Site__c),
                Component__c = l.Component__c, Quantity__c = l.Proposed_Qty__c, Allocated_Qty__c = 0,
                Unit_Cost__c = l.Unit_Cost__c, External_Id__c = 'PROP:' + l.Id));
            l.Created_PO__c = orderBySite.get(l.Supplier_Site__c);
        }
        insert orderLines;
        update lines;
        return orders.size();
    }
}