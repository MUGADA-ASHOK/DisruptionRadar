import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class DrManualDisruptionForm extends LightningElement {
    saving = false;

    handleSubmit(event) {
        event.preventDefault();
        if (this.saving) {
            return; // blocks a double click from creating two records
        }
        this.saving = true;
        const fields = event.detail.fields;
        fields.Source__c = 'Manual';
        fields.Status__c = 'New';
        fields.External_Id__c = `MANUAL:${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
        this.template.querySelector('lightning-record-edit-form').submit(fields);
    }

    handleSuccess(event) {
        this.saving = false;
        this.dispatchEvent(new ShowToastEvent({
            title: 'Disruption created', message: 'The disruption was saved.', variant: 'success'
        }));
        this.dispatchEvent(new CustomEvent('created', { detail: { recordId: event.detail.id } }));
    }

    handleError() {
        this.saving = false; // validation messages are shown by lightning-messages
    }

    handleCancel() {
        this.dispatchEvent(new CustomEvent('cancel'));
    }
}