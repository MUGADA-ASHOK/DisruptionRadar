import { LightningElement } from 'lwc';
import getRuns from '@salesforce/apex/IntegrationMonitorController.getRuns';

export default class DrIntegrationMonitor extends LightningElement {
    rows = []; error;
    columns = [
        { label: 'Run', fieldName: 'name' }, { label: 'Status', fieldName: 'status' },
        { label: 'Started', fieldName: 'started', type: 'date', typeAttributes: { year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' } },
        { label: 'HTTP', fieldName: 'http', type: 'number' }, { label: 'Received', fieldName: 'received', type: 'number' },
        { label: 'Created', fieldName: 'created', type: 'number' }, { label: 'Duplicates', fieldName: 'dups', type: 'number' },
        { label: 'Below threshold', fieldName: 'filtered', type: 'number' }, { label: 'Error', fieldName: 'err', wrapText: true }
    ];
    get lastStatus() { return this.rows.length ? this.rows[0].status : 'No runs'; }
    get created() { return this.rows.reduce((s, r) => s + (r.created || 0), 0); }
    get failed() { return this.rows.filter((r) => r.status === 'Failed').length; }
    get successRate() {
        if (!this.rows.length) { return 'n/a'; }
        return Math.round((this.rows.filter((r) => r.status === 'Success').length / this.rows.length) * 100) + '%';
    }
    async connectedCallback() {
        try {
            const data = await getRuns();
            this.rows = data.map((r) => ({ id: r.Id, name: r.Name, status: r.Status__c, started: r.Started_At__c, http: r.Http_Status__c,
                received: r.Records_Received__c, created: r.Records_Created__c, dups: r.Duplicates_Skipped__c,
                filtered: r.Records_Filtered__c, err: r.Error_Message__c }));
        } catch (e) { this.error = e?.body?.message || e?.message || 'Unknown error'; }
    }
}