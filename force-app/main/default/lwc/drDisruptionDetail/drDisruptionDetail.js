import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import STATUS_FIELD from '@salesforce/schema/Disruption_Event__c.Status__c';
import getAllowedStatuses from '@salesforce/apex/DisruptionController.getAllowedStatuses';
import updateStatus from '@salesforce/apex/DisruptionController.updateStatus';

export default class DrDisruptionDetail extends LightningElement {
    @api recordId;
    currentStatus;
    transitions = [];

    @wire(getRecord, { recordId: '$recordId', fields: [STATUS_FIELD] })
    wiredRecord({ data }) {
        if (data) {
            this.currentStatus = getFieldValue(data, STATUS_FIELD);
            this.loadTransitions();
        }
    }

    get hasTransitions() { return this.transitions.length > 0; }

    async loadTransitions() {
        try {
            this.transitions = await getAllowedStatuses({ currentStatus: this.currentStatus });
        } catch (e) {
            this.transitions = [];
        }
    }

    async handleTransition(event) {
        const next = event.target.dataset.status;
        try {
            await updateStatus({ eventId: this.recordId, newStatus: next });
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.dispatchEvent(new ShowToastEvent({ title: 'Status updated', message: `Now ${next}`, variant: 'success' }));
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Status change blocked', message: e?.body?.message || e?.message, variant: 'error'
            }));
        }
    }

    handleBack() {
        this.dispatchEvent(new CustomEvent('back'));
    }
}