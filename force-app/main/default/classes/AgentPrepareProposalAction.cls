public with sharing class AgentPrepareProposalAction {
    @InvocableMethod(label='Prepare Response Proposal'
        description='Creates a Draft proposal only. Cannot submit, approve or execute'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.prepareProposal(r)); }
        return out;
    }
}