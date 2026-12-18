public with sharing class AgentDisruptionSummaryAction {
    @InvocableMethod(label='Get Disruption Summary'
        description='Returns the facts of one disruption and its exposed supplier sites. Use this first when asked to investigate a disruption.'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.disruptionSummary(r)); }
        return out;
    }
}