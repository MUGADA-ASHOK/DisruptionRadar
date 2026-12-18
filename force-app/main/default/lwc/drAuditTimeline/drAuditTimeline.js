import { LightningElement, api } from 'lwc';
import getLog from '@salesforce/apex/ProposalController.getLog';

export default class DrAuditTimeline extends LightningElement {
    _proposalId;
    entries = [];

    @api
    get proposalId() { return this._proposalId; }
    set proposalId(value) { this._proposalId = value; this.load(); }

    get isEmpty() { return this.entries.length === 0; }

    connectedCallback() { if (!this._proposalId) { this.load(); } }

    async load() {
        try {
            const rows = await getLog({ proposalId: this._proposalId });
            this.entries = rows.map((r) => ({
                id: r.Id, action: r.Action__c,
                proposal: this._proposalId ? '' : r.Response_Proposal__r.Name,
                actor: r.Actor__r ? r.Actor__r.Name : 'System',
                when: new Date(r.Occurred_At__c).toLocaleString(),
                move: r.From_Status__c || r.To_Status__c ? `, ${r.From_Status__c || 'none'} to ${r.To_Status__c || 'none'}` : '',
                comment: r.Comment__c,
                dot: 'tl-dot ' + (r.Action__c === 'Blocked Attempt' || r.Action__c.includes('Failed') ? 'tl-red'
                    : (['Approved', 'Executed'].includes(r.Action__c) ? 'tl-green' : 'tl-blue'))
            }));
        } catch (e) {
            this.entries = [];
        }
    }
}