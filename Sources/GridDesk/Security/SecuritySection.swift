import SwiftUI

struct SecuritySection: View {
    private let security = MacSecurity.shared

    var body: some View {
        VStack(spacing: 10) {
            Card {
                HStack(spacing: 10) {
                    Image(systemName: missing.isEmpty ? "checkmark.shield.fill" : "exclamationmark.shield.fill").font(.system(size: 22))
                        .foregroundStyle(!isKnown ? AnyShapeStyle(.secondary) : missing.isEmpty ? AnyShapeStyle(.green) : AnyShapeStyle(.orange)).frame(width: 30)
                    Text(summary).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                if let problem = security.problem { NoticeRow(text: problem) }
            }
            Card {
                row(.firewall, L("security.firewall", "Firewall"), L("security.firewall.detail", "Checks connections that come in from the network"))
                row(.stealth, L("security.stealth", "Stealth mode"), L("security.stealth.detail", "The Mac doesn't answer strangers who probe it"))
                    .disabled(security.state.firewall != true)
                Divider()
                row(.screenSharing, L("security.sharing", "Screen Sharing"), security.state.screenSharing == true
                    ? L("security.sharing.on", "Anyone on the network who knows your name and password can connect")
                    : L("security.sharing.off", "To turn it on, GridDesk opens macOS's Sharing page"))
                Divider()
                Text(L("security.password", "macOS asks for your password when you change something here.")).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Card(title: L("security.others", "Only macOS can change these")) {
                fact(L("security.gatekeeper", "App check (Gatekeeper)"), security.state.gatekeeper, page: .privacy)
                fact(L("security.diskEncryption", "Disk encryption (FileVault)"), security.state.diskEncryption, page: .diskEncryption)
                fact(L("security.integrity", "System protection (SIP)"), security.state.integrityProtection)
                if let date = security.state.malwareListDate {
                    ValueRow(title: L("security.malware", "Malware protection (XProtect)"),
                             value: String(format: L("security.malware.date", "Updated %@"), date.formatted(.dateTime.day().month(.abbreviated))))
                }
            }
            .font(.system(size: 12))
        }
        .onAppear { security.refresh() }
    }

    private var isKnown: Bool { security.state != MacSecurity.State() }

    /// Protections that are switched off.
    private var missing: [String] {
        let state = security.state
        let all: [(Bool?, String)] = [(state.firewall, L("security.firewall", "Firewall")), (state.gatekeeper, "Gatekeeper"),
                                      (state.diskEncryption, "FileVault"), (state.integrityProtection, "SIP")]
        return all.filter { $0.0 == false }.map(\.1)
    }

    private var summary: String {
        if !isKnown { return L("security.checking", "Checking…") }
        return missing.isEmpty ? L("security.allOn", "All protections are on") : String(format: L("security.someOff", "Off: %@"), missing.formatted(.list(type: .and)))
    }

    private func row(_ item: MacSecurity.Switch, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 6) {
            SwitchRow(title: title, detail: detail, isOn: Binding(get: { security.isOn(item) ?? false }, set: { security.set(item, on: $0) }))
                .disabled(security.isOn(item) == nil || security.changing != nil)
            if security.changing == item { ProgressView().controlSize(.small) }
        }
    }

    private func fact(_ title: String, _ isOn: Bool?, page: MacSecurity.Page? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Circle().fill(isOn == true ? .green : isOn == false ? .orange : .gray).frame(width: 7, height: 7)
            Text(isOn == true ? L("security.on", "On") : isOn == false ? L("security.off", "Off") : L("security.unknown", "Unknown"))
            if let page { Button(L("security.open", "Settings")) { security.open(page) }.controlSize(.small) }
        }
        .accessibilityElement(children: .contain)
    }
}
