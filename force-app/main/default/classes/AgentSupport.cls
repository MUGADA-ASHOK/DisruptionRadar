public with sharing class AgentSupport {

    public class AgentException extends Exception {}

    private static AgentResponse reply(Boolean success, String text) {
        AgentResponse r = new AgentResponse();
        r.success = success;
        r.summary = text;
        return r;
    }

    /** Finds one disruption by Id or by name. Asks the user to be more specific if several match. */
    private static Disruption_Event__c resolve(String idOrName) {
        if (String.isBlank(idOrName)) { throw new AgentException('Please tell me which disruption (a name or an Id).'); }
        String key = idOrName.trim();
        List<Disruption_Event__c> rows;
        Id parsed;
        try { parsed = Id.valueOf(key); } catch (Exception e) { parsed = null; }
        String fields = 'SELECT Id, Name, Event_Type__c, Severity__c, Magnitude__c, Status__c, Source__c, Event_Time__c, '
            + 'Location_Description__c FROM Disruption_Event__c ';
        if (parsed != null) {
            rows = [SELECT Id, Name, Event_Type__c, Severity__c, Magnitude__c, Status__c, Source__c, Event_Time__c, Location_Description__c
                    FROM Disruption_Event__c WHERE Id = :parsed WITH USER_MODE];
        } else {
            String pattern = '%' + key + '%';
            rows = [SELECT Id, Name, Event_Type__c, Severity__c, Magnitude__c, Status__c, Source__c, Event_Time__c, Location_Description__c
                    FROM Disruption_Event__c WHERE Name LIKE :pattern WITH USER_MODE ORDER BY Event_Time__c DESC LIMIT 6];
        }
        for (Disruption_Event__c d : rows) {
            if (d.Name.equalsIgnoreCase(key)) { return d; }
        }
        if (rows.isEmpty()) { throw new AgentException('No disruption matches "' + key + '".'); }
        if (rows.size() > 1) {
            List<String> names = new List<String>();
            for (Disruption_Event__c d : rows) { names.add(d.Name); }
            throw new AgentException('More than one disruption matches. Ask the user which one: ' + String.join(names, '; '));
        }
        return rows[0];
    }

    private static void requireRun() {
        if (!FeatureManagement.checkPermission('Run_Analysis')) {
            throw new AgentException('This user does not have permission to run analyses.');
        }
    }

    public static AgentResponse disruptionSummary(AgentRequest req) {
        try {
            Disruption_Event__c ev = resolve(req.disruption);
            String text = ev.Name + ': ' + ev.Event_Type__c + ', severity ' + ev.Severity__c + ', status ' + ev.Status__c
                + ', source ' + ev.Source__c + ', time ' + ev.Event_Time__c + ', location ' + ev.Location_Description__c + '. ';
            if (ev.Source__c == 'USGS') {
                text += 'USGS reports that the earthquake happened. It does not say any supplier was damaged. ';
            }
            List<ExposureController.ExposureRow> rows = ExposureController.getExposures(ev.Id);
            if (rows.isEmpty()) {
                return reply(true, text + 'No exposure records exist yet. The exposure analysis has not been run, or no active supplier site is inside the radius.');
            }
            text += rows.size() + ' supplier site(s) are in the exposure list. Potential Exposure means near the event only, not damaged. ';
            for (ExposureController.ExposureRow r : rows) {
                text += r.siteName + ' (' + r.supplierName + '): ' + r.distanceKm + ' km, ' + r.status
                    + (String.isBlank(r.note) ? '' : ', note: ' + r.note) + '. ';
            }
            return reply(true, text);
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse runExposure(AgentRequest req) {
        try {
            requireRun();
            Disruption_Event__c ev = resolve(req.disruption);
            return reply(true, ExposureService.calculate(new Set<Id>{ ev.Id }).message
                + ' Use Get Disruption Summary to read the result.');
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse impactSummary(AgentRequest req) {
        try {
            Disruption_Event__c ev = resolve(req.disruption);
            List<Impact_Record__c> parts = ImpactController.getImpactRecords(ev.Id);
            if (parts.isEmpty()) {
                return reply(true, 'No impact results exist for ' + ev.Name + '. The impact analysis has not been run, or no site is exposed. I cannot state shortages or revenue.');
            }
            String text = 'Impact for ' + ev.Name + ' (scope: ' + parts[0].Scope__c + ', calculated ' + parts[0].Calculated_At__c + '). ';
            for (Impact_Record__c p : parts) {
                text += p.Component__r.Name + ': required ' + p.Required_Qty__c + ', net stock ' + p.Net_Available_Qty__c
                    + ', incoming counted ' + p.Usable_Incoming_Qty__c + ', incoming lost from exposed sites ' + p.Excluded_Incoming_Qty__c
                    + ', incoming too late ' + p.Late_Incoming_Qty__c + ', shortage ' + p.Shortage_Qty__c + '. ';
            }
            List<Impact_Order__c> orders = ImpactController.getImpactOrders(ev.Id);
            Decimal revenue = 0;
            for (Impact_Order__c o : orders) { revenue += o.Revenue_At_Risk__c; }
            text += orders.size() + ' customer order(s) are affected. Revenue at risk, counting each order once: ' + revenue + '. ';
            for (Impact_Order__c o : orders) {
                text += o.Customer_Order__r.Name + ' (' + o.Customer_Order__r.Customer_Name__c + ', due ' + o.Required_Date__c
                    + ', value ' + o.Revenue_At_Risk__c + '). ';
            }
            return reply(true, text);
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse runImpact(AgentRequest req) {
        try {
            requireRun();
            Disruption_Event__c ev = resolve(req.disruption);
            return reply(true, ImpactService.analyze(ev.Id, false).message + ' Use Get Impact Summary to read the numbers.');
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse compareSuppliers(AgentRequest req) {
        try {
            Disruption_Event__c ev = resolve(req.disruption);
            List<SupplierEvaluationService.ComponentEvaluation> evaluations = SupplierEvaluationService.evaluateAll(ev.Id);
            if (evaluations.isEmpty()) { return reply(true, 'No part of ' + ev.Name + ' has a shortage, so nothing needs sourcing, or the impact analysis has not been run.'); }
            String text = '';
            for (SupplierEvaluationService.ComponentEvaluation c : evaluations) {
                if (String.isNotBlank(req.part) && !c.componentName.containsIgnoreCase(req.part)) { continue; }
                text += c.componentName + ' short by ' + c.requiredQty + ' (needed by ' + c.earliestNeedDate + '). ' + c.message + ' ';
                for (SupplierEvaluationService.Candidate e : c.eligible) {
                    text += '#' + e.rank + ' ' + e.siteName + ' (' + e.supplierName + ') score ' + e.totalScore + ': ';
                    for (SupplierEvaluationService.CriterionScore s : e.breakdown) {
                        text += s.criterion + ' ' + s.rawValue + ' score ' + s.score + ' weight ' + s.weightPercent + '%; ';
                    }
                    text += 'estimated cost ' + e.estimatedCost + (e.meetsNeedDate ? ', on time. ' : ', NOT on time. ');
                }
                for (SupplierEvaluationService.Candidate r : c.rejected) {
                    text += 'Rejected ' + r.siteName + ': ' + String.join(r.rejectionReasons, '; ') + '. ';
                }
                if (c.recommendation != null) { text += c.recommendation + ' '; }
            }
            return reply(true, String.isBlank(text) ? 'No short part matches "' + req.part + '".' : text);
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse prepareProposal(AgentRequest req) {
        try {
            requireRun();
            Disruption_Event__c ev = resolve(req.disruption);
            ProposalService.GenerateResult r = ProposalService.generate(ev.Id);
            return reply(true, r.message + ' It is only a Draft. A person must submit it, a different authorised person must approve it, and only then can it be executed. I cannot do any of those steps.');
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }

    public static AgentResponse proposalStatus(AgentRequest req) {
        try {
            Disruption_Event__c ev = resolve(req.disruption);
            List<Response_Proposal__c> proposals = [
                SELECT Id, Name, Status__c, Total_Cost__c, Line_Count__c, Last_Message__c, Decision_Comment__c
                FROM Response_Proposal__c WHERE Disruption_Event__c = :ev.Id WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 3];
            if (proposals.isEmpty()) { return reply(true, 'There is no proposal for ' + ev.Name + ' yet.'); }
            String text = '';
            for (Response_Proposal__c p : proposals) {
                text += p.Name + ': status ' + p.Status__c + ', ' + p.Line_Count__c + ' line(s), total cost ' + p.Total_Cost__c + '. '
                    + (String.isBlank(p.Last_Message__c) ? '' : p.Last_Message__c + ' ')
                    + (String.isBlank(p.Decision_Comment__c) ? '' : 'Decision comment: ' + p.Decision_Comment__c + '. ');
                for (Approval_Log__c l : [
                    SELECT Action__c, Actor__r.Name, Occurred_At__c FROM Approval_Log__c
                    WHERE Response_Proposal__c = :p.Id WITH USER_MODE ORDER BY Occurred_At__c DESC LIMIT 3]) {
                    text += l.Action__c + ' by ' + l.Actor__r.Name + ' at ' + l.Occurred_At__c + '. ';
                }
            }
            return reply(true, text);
        } catch (Exception e) { return reply(false, e.getMessage()); }
    }
}