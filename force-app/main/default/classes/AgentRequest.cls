public with sharing class AgentRequest {
    @InvocableVariable(label='Disruption' description='Name or Id of the disruption, for example TEST A High Hsinchu. A partial name works.')
    public String disruption;
    @InvocableVariable(label='Part' description='Optional part name, for example C-100.')
    public String part;
}