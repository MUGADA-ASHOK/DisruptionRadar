import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import NAME_FIELD from '@salesforce/schema/Disruption_Event__c.Name';
import LAT_FIELD from '@salesforce/schema/Disruption_Event__c.Latitude__c';
import LON_FIELD from '@salesforce/schema/Disruption_Event__c.Longitude__c';
import canRun from '@salesforce/customPermission/Run_Analysis';
import canConfirm from '@salesforce/customPermission/Confirm_Disruption';
import getExposures from '@salesforce/apex/ExposureController.getExposures';
import runExposure from '@salesforce/apex/ExposureController.runExposure';
import setStatus from '@salesforce/apex/ExposureController.setStatus';

export default class DrExposurePanel extends LightningElement {
    @api recordId;
    canRun = canRun;
    rows = [];
    isLoading = true;
    running = false;
    saving = false;
    errorMessage;
    showNote = false;
    noteText = '';
    pendingRow;
    pendingMove;

    columns = [
        { label: 'Supplier site', fieldName: 'siteName', wrapText: true },
        { label: 'Supplier', fieldName: 'supplierName', wrapText: true },
        { label: 'City', fieldName: 'city' },
        { label: 'Distance (km)', fieldName: 'distanceKm', type: 'number',
          typeAttributes: { minimumFractionDigits: 2, maximumFractionDigits: 2 } },
        { label: 'Status', fieldName: 'status' },
        { label: 'Note', fieldName: 'note', wrapText: true },
        { type: 'action', typeAttributes: { rowActions: this.getRowActions.bind(this) } }
    ];

    @wire(getRecord, { recordId: '$recordId', fields: [NAME_FIELD, LAT_FIELD, LON_FIELD] })
    eventRecord;

    get isEmpty() { return !this.isLoading && !this.errorMessage && this.rows.length === 0; }
    get noteTitle() { return this.pendingMove === 'Cleared' ? 'Clear this site' : 'Confirm operational disruption'; }

    get markers() {
        const markers = [];
        const data = this.eventRecord && this.eventRecord.data;
        if (data) {
            const lat = getFieldValue(data, LAT_FIELD);
            const lon = getFieldValue(data, LON_FIELD);
            if (lat !== null && lon !== null) {
                markers.push({ location: { Latitude: lat, Longitude: lon },
                    title: getFieldValue(data, NAME_FIELD), description: 'Disruption', icon: 'standard:incident' });
            }
        }
        this.rows.forEach((r) => {
            if (r.latitude !== null && r.longitude !== null) {
                markers.push({ location: { Latitude: r.latitude, Longitude: r.longitude },
                    title: r.siteName, description: `${r.status}, ${r.distanceKm} km`, icon: 'standard:account' });
            }
        });
        return markers;
    }

    connectedCallback() {
        this.loadData();
    }

    getRowActions(row, doneCallback) {
        const actions = [];
        if (canConfirm) {
            (row.allowedMoves || []).forEach((move) => {
                actions.push({ label: move === 'Cleared' ? 'Clear this site' : 'Confirm disruption', name: move });
            });
        }
        if (actions.length === 0) {
            actions.push({ label: 'No actions available', name: 'none', disabled: true });
        }
        doneCallback(actions);
    }

    async loadData() {
        this.isLoading = true;
        this.errorMessage = undefined;
        try {
            this.rows = await getExposures({ eventId: this.recordId });
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
            this.rows = [];
        } finally {
            this.isLoading = false;
        }
    }

    async handleRun() {
        this.running = true;
        try {
            const result = await runExposure({ eventId: this.recordId });
            this.toast('Exposure analysis finished', result.message, 'success');
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            await this.loadData();
        } catch (e) {
            this.toast('Exposure analysis not run', e?.body?.message || e?.message, 'error');
        } finally {
            this.running = false;
        }
    }

    handleRowAction(event) {
        const move = event.detail.action.name;
        if (move === 'none') { return; }
        this.pendingRow = event.detail.row;
        this.pendingMove = move;
        this.noteText = '';
        this.showNote = true;
    }

    handleNoteChange(event) { this.noteText = event.detail.value; }
    closeNote() { this.showNote = false; }

    async saveNote() {
        this.saving = true;
        try {
            await setStatus({ exposureId: this.pendingRow.id, newStatus: this.pendingMove, note: this.noteText });
            this.showNote = false;
            this.toast('Status updated', `Now ${this.pendingMove}`, 'success');
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            await this.loadData();
        } catch (e) {
            this.toast('Status change blocked', e?.body?.message || e?.message, 'error');
        } finally {
            this.saving = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}