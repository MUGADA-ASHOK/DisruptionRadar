public with sharing class AgentResponse {
    @InvocableVariable(label='Success' description='False when the action could not run. The summary then says why.')
    public Boolean success;
    @InvocableVariable(label='Summary' description='Facts calculated by Salesforce. Report only these facts and numbers.')
    public String summary;
}