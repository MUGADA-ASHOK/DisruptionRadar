public with sharing class AgentProposalStatusAction {
    @InvocableMethod(label='Get Proposal Status'
        description='Returns the status and latest audit entries of proposals'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.proposalStatus(r)); }
        return out;
    }
}