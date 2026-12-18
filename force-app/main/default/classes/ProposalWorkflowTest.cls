@IsTest
private class ProposalWorkflowTest {

    private static User createUser(String alias, String permSetName) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(Alias = alias, Email = alias + '@example.com', EmailEncodingKey = 'UTF-8',
            LastName = alias, LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles', Username = alias + System.currentTimeMillis() + '@example.com');
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :permSetName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    private static Response_Proposal__c proposal() { return [SELECT Id, Name, Status__c, Total_Cost__c, Line_Count__c, Open_Key__c FROM Response_Proposal__c LIMIT 1]; }
    private static Integer logs(String action) { return [SELECT COUNT() FROM Approval_Log__c WHERE Action__c = :action]; }

    /** Draft that a planner has submitted and that is waiting for approval. Returns the proposal Id. */
    private static Id pendingApproval(User planner) {
        Disruption_Event__c ev = DrTestData.proposalScenario(1900);          // shortage 700
        Id proposalId = ProposalService.generate(ev.Id).proposalId;
        System.runAs(planner) { ProposalWorkflowService.submit(proposalId); }
        return proposalId;
    }

    @IsTest
    static void generateBuildsADraftFromTheShortage() {
        ProposalService.GenerateResult r = ProposalService.generate(DrTestData.proposalScenario(1900).Id);
        Response_Proposal__c p = proposal();
        Response_Proposal_Line__c line = [SELECT Required_Qty__c, Proposed_Qty__c, Unit_Cost__c FROM Response_Proposal_Line__c LIMIT 1];
        Assert.areEqual('Draft', p.Status__c);
        Assert.areEqual(1, p.Line_Count__c);
        Assert.areEqual(700, line.Proposed_Qty__c);
        Assert.areEqual(3500, p.Total_Cost__c);                              // 700 units at 5.00
        Assert.isNotNull(p.Open_Key__c);
        Assert.areEqual(1, logs('Generated'));
    }

    @IsTest
    static void generatingAgainRefreshesTheSameDraft() {
        Disruption_Event__c ev = DrTestData.proposalScenario(1900);
        Id first = ProposalService.generate(ev.Id).proposalId;
        Id second = ProposalService.generate(ev.Id).proposalId;
        Assert.areEqual(first, second);
        Assert.areEqual(1, [SELECT COUNT() FROM Response_Proposal_Line__c]);
    }

    @IsTest
    static void noShortageMeansNoProposal() {
        try {
            ProposalService.generate(DrTestData.proposalScenario(1000).Id);   // demand below net stock
            Assert.fail('Expected exception');
        } catch (ProposalService.ProposalException e) {
            Assert.isTrue(e.getMessage().contains('No proposal'));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Response_Proposal__c]);
    }

    @IsTest
    static void partsWithoutAnAlternativeAreListedAndOtherPartsStillGetLines() {
        Disruption_Event__c ev = DrTestData.proposalScenario(1900);
        Supplier_Site__c exposed = [SELECT Id FROM Supplier_Site__c WHERE Name = 'Exposed site'];
        Component__c lonely = DrTestData.component('Lonely part', 'None');
        DrTestData.supplierComponent(exposed, lonely, 500, 2, 10);            // only the exposed site makes it
        DrTestData.inventory(lonely, 0, 0);
        DrTestData.orderLine(DrTestData.order('CO-LONELY', 10, 5000), lonely, 100);
        ImpactService.analyze(ev.Id, false);

        ProposalService.GenerateResult r = ProposalService.generate(ev.Id);

        Assert.areEqual(1, r.lines);
        Assert.areEqual(1, r.uncovered.size());
        Assert.isTrue(r.uncovered[0].contains('Lonely part'));
    }

    @IsTest
    static void aProposalLineCannotExceedTheShortage() {
        ProposalService.generate(DrTestData.proposalScenario(1900).Id);
        Response_Proposal_Line__c line = [SELECT Id, Required_Qty__c FROM Response_Proposal_Line__c LIMIT 1];
        line.Proposed_Qty__c = line.Required_Qty__c + 1;
        Database.SaveResult result = Database.update(line, false);
        Assert.isFalse(result.isSuccess());
    }

    @IsTest
    static void fullHappyPathCreatesThePurchaseOrderAndReservesCapacity() {
        User planner = createUser('wfplan', 'DR_Planner');
        User manager = createUser('wfmgr', 'DR_Manager');
        Id proposalId = pendingApproval(planner);
        Assert.areEqual('Pending Approval', proposal().Status__c);

        System.runAs(manager) {
            ProposalWorkflowService.decide(proposalId, 'Approved', 'Looks right');
            ProposalWorkflowService.Outcome o = ProposalWorkflowService.execute(proposalId);
            Assert.isTrue(o.ok, o.message);
        }

        Assert.areEqual('Executed', proposal().Status__c);
        Assert.isNull(proposal().Open_Key__c);
        Purchase_Order_Line__c line = [SELECT Quantity__c FROM Purchase_Order_Line__c WHERE External_Id__c LIKE 'PROP:%'];
        Assert.areEqual(700, line.Quantity__c);
        Assert.areEqual(2300, [SELECT Available_Capacity__c FROM Supplier_Component__c WHERE Supplier_Site__r.Name = 'Alt site'].Available_Capacity__c);
        Assert.areEqual(1, logs('Approved'));
        Assert.areEqual(1, logs('Executed'));
    }

    @IsTest
    static void aSecondExecutionIsRefusedAndLogged() {
        User planner = createUser('wfplan2', 'DR_Planner');
        User manager = createUser('wfmgr2', 'DR_Manager');
        Id proposalId = pendingApproval(planner);
        System.runAs(manager) {
            ProposalWorkflowService.decide(proposalId, 'Approved', null);
            ProposalWorkflowService.execute(proposalId);
            try {
                ProposalWorkflowService.execute(proposalId);
                Assert.fail('Expected the second execution to be refused');
            } catch (ProposalWorkflowService.WorkflowException e) {
                Assert.isTrue(e.getMessage().contains('only once'));
            }
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Purchase_Order__c WHERE External_Id__c LIKE 'PROP:%']);
        Assert.areEqual(1, logs('Blocked Attempt'));
    }

    @IsTest
    static void anUnapprovedProposalCannotBeExecuted() {
        User planner = createUser('wfplan3', 'DR_Planner');
        User manager = createUser('wfmgr3', 'DR_Manager');
        Id proposalId = pendingApproval(planner);
        System.runAs(manager) {
            try {
                ProposalWorkflowService.execute(proposalId);
                Assert.fail('Expected refusal');
            } catch (ProposalWorkflowService.WorkflowException e) {
                Assert.isTrue(e.getMessage().contains('Pending Approval'));
            }
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Purchase_Order__c WHERE External_Id__c LIKE 'PROP:%']);
    }

    @IsTest
    static void aSubmitterCannotApproveTheirOwnProposal() {
        User manager = createUser('wfmgr4', 'DR_Manager');
        Disruption_Event__c ev = DrTestData.proposalScenario(1900);
        Id proposalId = ProposalService.generate(ev.Id).proposalId;
        System.runAs(manager) {
            ProposalWorkflowService.submit(proposalId);
            try {
                ProposalWorkflowService.decide(proposalId, 'Approved', null);
                Assert.fail('Expected refusal');
            } catch (ProposalWorkflowService.WorkflowException e) {
                Assert.isTrue(e.getMessage().contains('submitted yourself'));
            }
        }
        Assert.areEqual('Pending Approval', proposal().Status__c);
    }

    @IsTest
    static void capacityDroppingAfterApprovalFailsSafely() {
        User planner = createUser('wfplan5', 'DR_Planner');
        User manager = createUser('wfmgr5', 'DR_Manager');
        Id proposalId = pendingApproval(planner);
        System.runAs(manager) { ProposalWorkflowService.decide(proposalId, 'Approved', null); }

        Supplier_Component__c alt = [SELECT Id FROM Supplier_Component__c WHERE Supplier_Site__r.Name = 'Alt site'];
        alt.Available_Capacity__c = 100;
        update alt;

        System.runAs(manager) {
            ProposalWorkflowService.Outcome o = ProposalWorkflowService.execute(proposalId);
            Assert.isFalse(o.ok);
        }
        Assert.areEqual('Execution Failed', proposal().Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Purchase_Order__c WHERE External_Id__c LIKE 'PROP:%']);
        Assert.areEqual(100, [SELECT Available_Capacity__c FROM Supplier_Component__c WHERE Id = :alt.Id].Available_Capacity__c);
    }

    @IsTest
    static void aPlannerCannotApproveThroughTheController() {
        User planner = createUser('wfplan6', 'DR_Planner');
        Id proposalId = pendingApproval(planner);
        System.runAs(planner) {
            ProposalController.ActionResult r = ProposalController.decide(proposalId, 'Approved', 'Trying anyway');
            Assert.isFalse(r.ok);
            Assert.isTrue(r.message.contains('Approve_Proposals'));
            Assert.isFalse(ProposalController.execute(proposalId).ok);
        }
        Assert.areEqual('Pending Approval', proposal().Status__c);
        Assert.areEqual(2, logs('Blocked Attempt'));
    }

    @IsTest
    static void rejectingNeedsAReasonAndClosesTheProposal() {
        User planner = createUser('wfplan7', 'DR_Planner');
        User manager = createUser('wfmgr7', 'DR_Manager');
        Id proposalId = pendingApproval(planner);
        System.runAs(manager) {
            try {
                ProposalWorkflowService.decide(proposalId, 'Rejected', 'no');
                Assert.fail('Expected exception');
            } catch (ProposalWorkflowService.WorkflowException e) {
                Assert.isTrue(e.getMessage().contains('reason'));
            }
            ProposalWorkflowService.decide(proposalId, 'Rejected', 'Cost is too high');
        }
        Assert.areEqual('Rejected', proposal().Status__c);
        Assert.isNull(proposal().Open_Key__c);
    }
}