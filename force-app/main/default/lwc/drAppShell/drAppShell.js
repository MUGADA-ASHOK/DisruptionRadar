import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';

const NAV = [
    { key: 'command', label: 'Command Center', view: true },
    { key: 'disruptions', label: 'Disruption Monitoring', view: true },
    { key: 'suppliers', label: 'Suppliers', object: 'Account' },
    { key: 'components', label: 'Components & Inventory', object: 'Component__c' },
    { key: 'impact', label: 'Impact Analysis', view: true },
    { key: 'comparison', label: 'Supplier Comparison', view: true },
    { key: 'proposals', label: 'Response Proposals', view: true },
    { key: 'approvals', label: 'Approval Center', view: true },
    { key: 'agent', label: 'Agentforce Workspace', view: true },
    { key: 'audit', label: 'Audit Timeline', view: true },
    { key: 'integrations', label: 'Integration Monitoring', view: true }
];

export default class DrAppShell extends NavigationMixin(LightningElement) {
    activeKey = 'command';
    selectedId;

    get navItems() {
        return NAV.map((n) => ({
            ...n,
            disabled: false,
            cssClass: 'dr-nav-btn' + (n.key === this.activeKey ? ' dr-active' : '')
        }));
    }
    is(key) { return this.activeKey === key; }
    get showCommand() { return this.is('command'); }
    get showMonitor() { return this.is('disruptions') && !this.selectedId; }
    get showDetail() { return this.is('disruptions') && !!this.selectedId; }
    get showImpact() { return this.is('impact'); }
    get showComparison() { return this.is('comparison'); }
    get showProposals() { return this.is('proposals'); }
    get showApprovals() { return this.is('approvals'); }
    get showAgent() { return this.is('agent'); }
    get showAudit() { return this.is('audit'); }
    get showIntegrations() { return this.is('integrations'); }

    handleNav(event) {
        const item = NAV.find((n) => n.key === event.currentTarget.dataset.key);
        if (item.view) {
            this.activeKey = item.key;
            this.selectedId = undefined;
        } else if (item.object) {
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: { objectApiName: item.object, actionName: 'list' },
                state: { filterName: 'Recent' }
            });
        }
    }
    handleSelect(event) { this.selectedId = event.detail.recordId; }
    handleBack() { this.selectedId = undefined; }
}