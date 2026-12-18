import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import CURRENCY from '@salesforce/i18n/currency';
import canPrepare from '@salesforce/customPermission/Run_Analysis';
import canApprove from '@salesforce/customPermission/Approve_Proposals';
import canExecute from '@salesforce/customPermission/Execute_Proposals';
import getSourcingDisruptions from '@salesforce/apex/SourcingController.getSourcingDisruptions';
import getProposals from '@salesforce/apex/ProposalController.getProposals';
import getLines from '@salesforce/apex/ProposalController.getLines';
import generate from '@salesforce/apex/ProposalController.generate';
import submit from '@salesforce/apex/ProposalController.submit';
import decide from '@salesforce/apex/ProposalController.decide';
import execute from '@salesforce/apex/ProposalController.execute';

const COLUMNS = [
    { label: 'Proposal', fieldName: 'name' },
    { label: 'Disruption', fieldName: 'disruption', wrapText: true },
    { label: 'Status', fieldName: 'status' },
    { label: 'Lines', fieldName: 'lineCount', type: 'number' },
    { label: 'Total cost', fieldName: 'totalCost', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
    { label: 'Submitted by', fieldName: 'submittedBy' }
];
const LINE_COLUMNS = [
    { label: 'Part', fieldName: 'part' }, { label: 'Supplier site', fieldName: 'site', wrapText: true },
    { label: 'Shortage', fieldName: 'required', type: 'number' }, { label: 'Proposed', fieldName: 'proposed', type: 'number' },
    { label: 'Unit cost', fieldName: 'unitCost', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
    { label: 'Line total', fieldName: 'total', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
    { label: 'Lead (days)', fieldName: 'lead', type: 'number' }, { label: 'Score', fieldName: 'score', type: 'number' },
    { label: 'Why', fieldName: 'why', wrapText: true }
];

export default class DrProposalCenter extends LightningElement {
    @api mode = 'proposals';
    columns = COLUMNS;
    lineColumns = LINE_COLUMNS;
    canPrepare = canPrepare;
    rows = [];
    lines = [];
    eventOptions = [];
    eventId;
    selected;
    selectedRows = [];
    comment = '';
    busy = false;

    get isProposalsMode() { return this.mode !== 'approvals'; }
    get title() { return this.isProposalsMode ? 'Response Proposals' : 'Approval Center'; }
    get isEmpty() { return this.rows.length === 0; }
    get showSubmit() { return canPrepare && this.selected && ['Draft', 'Requires Changes'].includes(this.selected.status); }
    get showDecide() { return canApprove && this.selected && this.selected.status === 'Pending Approval'; }
    get showExecute() { return canExecute && this.selected && this.selected.status === 'Approved'; }

    connectedCallback() {
        this.load();
        if (this.isProposalsMode) { this.loadEvents(); }
    }

    async loadEvents() {
        try {
            const list = await getSourcingDisruptions();
            this.eventOptions = list.map((d) => ({ label: `${d.Name} (${d.Shortage_Component_Count__c} part(s) short)`, value: d.Id }));
        } catch (e) { this.eventOptions = []; }
    }

    async load() {
        try {
            const data = await getProposals({ mode: this.mode });
            this.rows = data.map((p) => ({
                id: p.Id, name: p.Name, status: p.Status__c, disruption: p.Disruption_Event__r.Name,
                lineCount: p.Line_Count__c, totalCost: p.Total_Cost__c,
                submittedBy: p.Submitted_By__r ? p.Submitted_By__r.Name : '',
                summary: p.Summary__c, message: p.Last_Message__c
            }));
            if (this.selected) { this.selected = this.rows.find((r) => r.id === this.selected.id); }
            if (this.selected) { await this.loadLines(); }
        } catch (e) { this.toast('Could not load proposals', this.err(e), 'error'); }
    }

    async loadLines() {
        const data = await getLines({ proposalId: this.selected.id });
        this.lines = data.map((l) => ({
            id: l.Id, part: l.Component__r.Name, site: l.Supplier_Site__r.Name, required: l.Required_Qty__c,
            proposed: l.Proposed_Qty__c, unitCost: l.Unit_Cost__c, total: l.Line_Total_Cost__c,
            lead: l.Lead_Time_Days__c, score: l.Score__c, why: l.Explanation__c
        }));
    }

    handleEvent(event) { this.eventId = event.detail.value; }
    handleComment(event) { this.comment = event.detail.value; }

    async handleSelect(event) {
        const row = event.detail.selectedRows[0];
        this.selected = row;
        this.selectedRows = row ? [row.id] : [];
        this.comment = '';
        if (row) { await this.loadLines(); }
    }

    async run(call, args) {
        this.busy = true;
        try {
            const result = await call(args);
            this.toast(result.ok ? 'Done' : 'Not done', result.message, result.ok ? 'success' : 'error');
            await this.load();
        } catch (e) { this.toast('Error', this.err(e), 'error'); } finally { this.busy = false; }
    }

    handleGenerate() { return this.run(generate, { eventId: this.eventId }); }
    handleSubmit() { return this.run(submit, { proposalId: this.selected.id }); }
    handleExecute() { return this.run(execute, { proposalId: this.selected.id }); }
    handleDecide(event) {
        return this.run(decide, { proposalId: this.selected.id, decision: event.target.dataset.decision, comment: this.comment });
    }

    err(e) { return e?.body?.message || e?.message || 'Unknown error'; }
    toast(title, message, variant) { this.dispatchEvent(new ShowToastEvent({ title, message, variant })); }
}