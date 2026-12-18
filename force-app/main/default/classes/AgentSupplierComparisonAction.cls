public with sharing class AgentSupplierComparisonAction {
    @InvocableMethod(label='Compare Alternative Suppliers'
        description='Returns eligible suppliers with score breakdown and rejected suppliers with reasons'
        category='DisruptionRadar')
    public static List<AgentResponse> run(List<AgentRequest> requests) {
        List<AgentResponse> out = new List<AgentResponse>();
        for (AgentRequest r : requests) { out.add(AgentSupport.compareSuppliers(r)); }
        return out;
    }
}