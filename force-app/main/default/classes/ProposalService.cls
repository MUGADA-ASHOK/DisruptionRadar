public with sharing class ProposalService {

    public class ProposalException extends Exception {}

    public class GenerateResult {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;
        @AuraEnabled public Integer lines = 0;
        @AuraEnabled public List<String> uncovered = new List<String>();
        @AuraEnabled public String message;
    }

    /** Draft proposal from real shortages and the top eligible supplier for each part. */
    public static GenerateResult generate(Id eventId) {
        List<Disruption_Event__c> events = [SELECT Id, Status__c FROM Disruption_Event__c WHERE Id = :eventId WITH USER_MODE];
        if (events.isEmpty()) { throw new ProposalException('Disruption not found or not accessible.'); }
        if (events[0].Status__c == 'Dismissed' || events[0].Status__c == 'Resolved') {
            throw new ProposalException('A ' + events[0].Status__c + ' disruption cannot get a proposal.');
        }
        Response_Proposal__c proposal;
        for (Response_Proposal__c p : [
            SELECT Id, Name, Status__c FROM Response_Proposal__c
            WHERE Disruption_Event__c = :eventId AND Open_Key__c != null WITH USER_MODE
        ]) { proposal = p; }
        if (proposal != null && proposal.Status__c != 'Draft' && proposal.Status__c != 'Requires Changes') {
            throw new ProposalException(proposal.Name + ' is already ' + proposal.Status__c
                + '. Finish or decide it before preparing another.');
        }

        GenerateResult result = new GenerateResult();
        List<Response_Proposal_Line__c> lines = new List<Response_Proposal_Line__c>();
        for (SupplierEvaluationService.ComponentEvaluation ev : SupplierEvaluationService.evaluateAll(eventId)) {
            if (!ev.hasEligible) {
                result.uncovered.add(ev.componentName + ' (short ' + ev.requiredQty + '): ' + ev.message);
                continue;
            }
            SupplierEvaluationService.Candidate top = ev.eligible[0];
            lines.add(new Response_Proposal_Line__c(
                Component__c = ev.componentId, Supplier_Site__c = top.siteId,
                Supplier_Component__c = top.supplierComponentId, Required_Qty__c = ev.requiredQty,
                Proposed_Qty__c = ev.requiredQty, Unit_Cost__c = top.unitCost, Lead_Time_Days__c = top.leadTimeDays,
                Score__c = top.totalScore,
                Explanation__c = (ev.recommendation + ' ' + ev.rejected.size() + ' other site(s) were rejected.').left(2000)));
        }
        if (lines.isEmpty()) {
            throw new ProposalException('No proposal can be prepared: ' + (result.uncovered.isEmpty()
                ? 'there is no shortage.' : 'no short part has an eligible alternative supplier.'));
        }

        String summary = result.uncovered.isEmpty() ? 'Every short part is covered.'
            : 'Not covered (no eligible alternative): ' + String.join(result.uncovered, ' | ');
        if (proposal == null) {
            proposal = new Response_Proposal__c(Disruption_Event__c = eventId, Status__c = 'Draft',
                Open_Key__c = String.valueOf(eventId), Summary__c = summary.left(5000));
            insert proposal;
        } else {
            delete [SELECT Id FROM Response_Proposal_Line__c WHERE Response_Proposal__c = :proposal.Id];
            proposal.Status__c = 'Draft';
            proposal.Summary__c = summary.left(5000);
            update proposal;
        }
        for (Response_Proposal_Line__c l : lines) {
            l.Response_Proposal__c = proposal.Id;
            l.Unique_Key__c = String.valueOf(proposal.Id) + '|' + String.valueOf(l.Component__c);
        }
        insert lines;
        AuditService.log(proposal.Id, 'Generated', null, 'Draft', lines.size() + ' line(s) prepared.');

        result.proposalId = proposal.Id;
        result.proposalName = [SELECT Name FROM Response_Proposal__c WHERE Id = :proposal.Id].Name;
        result.lines = lines.size();
        result.message = result.proposalName + ' prepared as a Draft with ' + lines.size() + ' line(s).'
            + (result.uncovered.isEmpty() ? '' : ' ' + result.uncovered.size() + ' part(s) have no eligible alternative.');
        return result;
    }

    /** Revalidates quantity, supplier eligibility and capacity against today's data. Empty list means valid. */
    public static List<String> validate(Id proposalId) {
        List<String> problems = new List<String>();
        List<Response_Proposal__c> found = [
            SELECT Id, Disruption_Event__c FROM Response_Proposal__c WHERE Id = :proposalId WITH USER_MODE];
        if (found.isEmpty()) { problems.add('Proposal not found.'); return problems; }
        Id eventId = found[0].Disruption_Event__c;
        List<Response_Proposal_Line__c> lines = [
            SELECT Id, Component__c, Component__r.Name, Supplier_Component__c, Supplier_Site__r.Name, Proposed_Qty__c
            FROM Response_Proposal_Line__c WHERE Response_Proposal__c = :proposalId WITH USER_MODE];
        if (lines.isEmpty()) { problems.add('The proposal has no lines.'); return problems; }

        Set<Id> parts = new Set<Id>();
        Set<Id> supplierComponents = new Set<Id>();
        for (Response_Proposal_Line__c l : lines) { parts.add(l.Component__c); supplierComponents.add(l.Supplier_Component__c); }
        Map<Id, Decimal> shortage = new Map<Id, Decimal>();
        for (Impact_Record__c r : [
            SELECT Component__c, Shortage_Qty__c FROM Impact_Record__c
            WHERE Disruption_Event__c = :eventId AND Component__c IN :parts WITH USER_MODE]) {
            shortage.put(r.Component__c, r.Shortage_Qty__c);
        }
        Map<Id, Decimal> capacity = new Map<Id, Decimal>();
        for (Supplier_Component__c sc : [
            SELECT Id, Available_Capacity__c FROM Supplier_Component__c WHERE Id IN :supplierComponents WITH USER_MODE]) {
            capacity.put(sc.Id, sc.Available_Capacity__c);
        }
        Map<Id, SupplierEvaluationService.ComponentEvaluation> evaluations =
            new Map<Id, SupplierEvaluationService.ComponentEvaluation>();
        for (SupplierEvaluationService.ComponentEvaluation ev :
                SupplierEvaluationService.evaluateMany(eventId, parts, SupplierEvaluationService.weightsFromConfig())) {
            evaluations.put(ev.componentId, ev);
        }

        for (Response_Proposal_Line__c l : lines) {
            String label = l.Component__r.Name + ' from ' + l.Supplier_Site__r.Name;
            Decimal qty = l.Proposed_Qty__c == null ? 0 : l.Proposed_Qty__c;
            Decimal current = shortage.get(l.Component__c) == null ? 0 : shortage.get(l.Component__c);
            Decimal cap = capacity.get(l.Supplier_Component__c) == null ? 0 : capacity.get(l.Supplier_Component__c);
            if (qty <= 0) { problems.add(label + ': quantity must be above zero.'); }
            if (qty > current) {
                problems.add(label + ': quantity ' + qty + ' is more than the validated shortage ' + current + '.');
            }
            if (cap < qty) { problems.add(label + ': available capacity ' + cap + ' is below the quantity ' + qty + '.'); }
            Boolean stillEligible = false;
            List<String> why = new List<String>();
            SupplierEvaluationService.ComponentEvaluation ev = evaluations.get(l.Component__c);
            if (ev != null) {
                for (SupplierEvaluationService.Candidate c : ev.eligible) {
                    if (c.supplierComponentId == l.Supplier_Component__c) { stillEligible = true; }
                }
                for (SupplierEvaluationService.Candidate c : ev.rejected) {
                    if (c.supplierComponentId == l.Supplier_Component__c) { why = c.rejectionReasons; }
                }
            }
            if (!stillEligible) {
                problems.add(label + ': supplier is no longer eligible' + (why.isEmpty() ? '.' : ' (' + String.join(why, '; ') + ').'));
            }
        }
        return problems;
    }
}