import Cocoa
import WebKit
import AVFoundation
import CoreAudio

// Afinador para Mac: mostra o index.html e entrega a ele todas as entradas da interface de áudio.
let auto = CommandLine.arguments.contains("--teste")

struct Entrada { let id: AudioDeviceID; let nome: String; let canais: Int }

func endereco(_ s: AudioObjectPropertySelector, _ e: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: e, mElement: kAudioObjectPropertyElementMain)
}
func canais(_ d: AudioDeviceID) -> Int {
    var a = endereco(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput), t: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(d, &a, 0, nil, &t) == noErr, t > 0 else { return 0 }
    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(t), alignment: 16); defer { p.deallocate() }
    guard AudioObjectGetPropertyData(d, &a, 0, nil, &t, p) == noErr else { return 0 }
    return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
}
func entradas() -> [Entrada] {
    var a = endereco(kAudioHardwarePropertyDevices), t: UInt32 = 0
    let s = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(s, &a, 0, nil, &t) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(t) / MemoryLayout<AudioDeviceID>.size)
    guard !ids.isEmpty, AudioObjectGetPropertyData(s, &a, 0, nil, &t, &ids) == noErr else { return [] }
    return ids.compactMap { d in
        let n = canais(d); if n == 0 { return nil }
        var b = endereco(kAudioObjectPropertyName), u = UInt32(MemoryLayout<CFString?>.size), nome: Unmanaged<CFString>?
        let ok = AudioObjectGetPropertyData(d, &b, 0, nil, &u, &nome) == noErr
        return Entrada(id: d, nome: ok ? (nome?.takeRetainedValue() as String? ?? "Entrada") : "Entrada", canais: n)
    }
}
func taxa(_ d: AudioDeviceID) -> Double {
    var a = endereco(kAudioDevicePropertyNominalSampleRate), t = UInt32(MemoryLayout<Float64>.size), r: Float64 = 48000
    return AudioObjectGetPropertyData(d, &a, 0, nil, &t, &r) == noErr && r > 0 ? r : 48000
}

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var janela: NSWindow!, web: WKWebView!
    var disp: AudioDeviceID = 0, proc: AudioDeviceIOProcID?
    let fila = DispatchQueue(label: "afinador.audio", qos: .userInteractive)
    var bloco = [Int16](), N = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        let c = WKWebViewConfiguration(), k = WKUserContentController()
        k.add(self, name: "nativo")
        if !auto, let s = UserDefaults.standard.string(forKey: "estado"), let d = try? JSONEncoder().encode(s), let j = String(data: d, encoding: .utf8) {
            k.addUserScript(WKUserScript(source: "window.__salvo=\(j)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        c.userContentController = k
        c.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: c); web.navigationDelegate = self; web.uiDelegate = self
        janela = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        janela.title = "Afinador"; janela.contentView = web; janela.minSize = NSSize(width: 400, height: 500)
        janela.center(); if !auto { janela.setFrameAutosaveName("principal") }
        janela.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        let u = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { parar() }

    func js(_ s: String) { DispatchQueue.main.async { self.web.evaluateJavaScript(s, completionHandler: nil) } }
    func texto(_ o: Any) -> String { String(data: try! JSONSerialization.data(withJSONObject: o, options: [.fragmentsAllowed]), encoding: .utf8)! }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any], let cmd = b["cmd"] as? String else { return }
        switch cmd {
        case "salvar": if !auto, let d = b["dados"] as? String { UserDefaults.standard.set(d, forKey: "estado") }
        case "parar": parar()
        case "iniciar":
            let id = AudioDeviceID((b["id"] as? NSNumber)?.uint32Value ?? 0)
            if auto { iniciar(id); return }
            AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async {
                if ok { self.iniciar(id) } else { self.js("nativoErro('O microfone está bloqueado. Abra Ajustes do Sistema, Privacidade e Segurança, Microfone, e ative o Afinador.')") }
            } }
        default: break
        }
    }

    func iniciar(_ pedido: AudioDeviceID) {
        parar()
        let E = entradas()
        guard let e = E.first(where: { $0.id == pedido }) ?? E.max(by: { $0.canais < $1.canais }) else { js("nativoErro('Nenhuma entrada de áudio encontrada.')"); return }
        let n = min(e.canais, 32), r = taxa(e.id); N = n; disp = e.id; bloco.removeAll(keepingCapacity: true)
        let st = AudioDeviceCreateIOProcIDWithBlock(&proc, e.id, fila) { [weak self] _, ent, _, sai, _ in
            guard let self = self else { return }
            if auto { self.tocar(sai) }
            let L = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: ent))
            var P = [(UnsafePointer<Float>, Int, Int)](), F = Int.max
            for x in L { guard let d = x.mData, x.mNumberChannels > 0 else { continue }
                let c = Int(x.mNumberChannels), f = Int(x.mDataByteSize) / 4 / c; F = min(F, f)
                for i in 0..<c where P.count < n { P.append((UnsafePointer(d.assumingMemoryBound(to: Float.self)), i, c)) } }
            guard P.count == n, F > 0, F != Int.max else { return }
            for i in 0..<F { for (p, o, c) in P { self.bloco.append(Int16(max(-1, min(1, p[i * c + o])) * 32767)) } }
            self.enviar(2048)
        }
        guard st == noErr, AudioDeviceStart(e.id, proc) == noErr else { parar(); js("nativoErro('O macOS não abriu esta entrada de áudio. Confira se a interface está ligada.')"); return }
        js("nativoInicio(\(n),\(r),\(texto(e.nome)),\(texto(E.map { ["id": Int($0.id), "nome": $0.nome, "n": $0.canais] as [String: Any] })),\(e.id))")
    }
    // Só no teste: devolve um WAV de 16 canais pela própria interface virtual
    var sinal = [Float](), pos = 0
    func carregar(_ f: String) {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: f)) else { print("sem arquivo", f); return }
        let v = d.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }.map { Float($0) / 32768 }
        fila.async { self.sinal = v; self.pos = 0 }
    }
    func tocar(_ s: UnsafeMutablePointer<AudioBufferList>) {
        for b in UnsafeMutableAudioBufferListPointer(s) { guard let d = b.mData, b.mNumberChannels == 16 else { continue }
            let p = d.assumingMemoryBound(to: Float.self), n = Int(b.mDataByteSize) / 4
            for i in 0..<n { p[i] = pos < sinal.count ? sinal[pos] : 0; pos += pos < sinal.count ? 1 : 0 } }
    }
    var quadros = 0, picos = [Int16](), seg = 0
    func enviar(_ minimo: Int) {
        guard N > 0, bloco.count >= minimo * N else { return }
        if auto { // registro por segundo do que o macOS entregou
            if picos.count != N { picos = [Int16](repeating: 0, count: N) }
            for (i, v) in bloco.enumerated() where v > picos[i % N] { picos[i % N] = v }
            quadros += bloco.count / N
            if quadros / 48000 > seg { seg = quadros / 48000; print("AUDIO", seg, picos.prefix(12).map { String($0) }.joined(separator: ",")); fflush(stdout); picos = [Int16](repeating: 0, count: N) }
        }
        let d = bloco.withUnsafeBytes { Data($0) }; bloco.removeAll(keepingCapacity: true)
        js("nativoAudio('\(d.base64EncodedString())',\(N))")
    }
    func parar() { if let p = proc { AudioDeviceStop(disp, p); AudioDeviceDestroyIOProcID(disp, p); proc = nil } }

    // Abre links no navegador e o seletor de arquivos
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler h: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.navigationType == .linkActivated, let u = a.request.url, u.scheme == "https" { NSWorkspace.shared.open(u); h(.cancel) } else { h(.allow) }
    }
    func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo, completionHandler h: @escaping ([URL]?) -> Void) {
        let o = NSOpenPanel(); o.begin { h($0 == .OK ? o.urls : nil) }
    }

    // Teste automático: usa a interface com mais entradas e grava o resultado
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard auto else { return }
        print("ENTRADAS", entradas().map { "\($0.nome):\($0.canais)" }); fflush(stdout)
        let passo = { (t: Double, s: String) in DispatchQueue.main.asyncAfter(deadline: .now() + t) { w.evaluateJavaScript(s) { r, e in print("JS", r ?? "-", e.map { "\($0)" } ?? ""); fflush(stdout) } } }
        passo(1, "document.getElementById('live').click();1")
        passo(3, "document.getElementById('learn').click();document.getElementById('msg').textContent+'|'+document.querySelectorAll('#bars>div').length")
        passo(12.5, "'MAPA '+document.getElementById('msg').textContent+'|'+[...document.querySelectorAll('#chs select')].map(s=>s.value).join()")
        DispatchQueue.main.asyncAfter(deadline: .now() + 13.5) { self.carregar("parafusos.wav") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { self.carregar("aprender.wav") }
        passo(22.5, "'LEITURA '+document.getElementById('msg').textContent+'|'+document.getElementById('drum').textContent")
        DispatchQueue.main.asyncAfter(deadline: .now() + 23.5) {
            w.takeSnapshot(with: nil) { i, _ in
                if let t = i?.tiffRepresentation, let p = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? p.write(to: URL(fileURLWithPath: "teste.png")) }
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared, d = App()
app.setActivationPolicy(.regular); app.delegate = d
let menu = NSMenu(), i1 = NSMenuItem(), m1 = NSMenu(), i2 = NSMenuItem(), m2 = NSMenu(title: "Editar")
m1.addItem(withTitle: "Ocultar Afinador", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
m1.addItem(withTitle: "Encerrar Afinador", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
m2.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
m2.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
i1.submenu = m1; i2.submenu = m2; menu.addItem(i1); menu.addItem(i2); app.mainMenu = menu
app.run()
