import AppKit

/// Where the app lives and that there is one of it. Two copies would both answer every slide.
enum Home {
    private static let here = Bundle.main.bundlePath
    /// On the disk image it came on, or where macOS runs a fresh download from: gone at the next login.
    static let passing = here.hasPrefix("/Volumes/") || here.contains("/AppTranslocation/")
    private static let place = URL(fileURLWithPath: "/Applications/Padjust.app")

    /// True when another copy takes over and this one is about to quit.
    static func settle() -> Bool {
        if passing && !CommandLine.arguments.contains("--here") {
            if let there = version(place), let mine = version(Bundle.main.bundleURL), there.compare(mine, options: .numeric) != .orderedAscending {
                open(); return true
            }
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert(), t = words[Text.code] ?? words["en"]!
            a.messageText = t[0]; a.informativeText = t[1]
            a.addButton(withTitle: t[2]); a.addButton(withTitle: t[3])
            if a.runModal() == .alertFirstButtonReturn {
                quitOthers()
                do {
                    let f = FileManager.default, new = place.deletingLastPathComponent().appendingPathComponent(".Padjust-\(getpid()).app")
                    try f.copyItem(at: Bundle.main.bundleURL, to: new)          // whole before the old one goes
                    if f.fileExists(atPath: place.path) { try f.trashItem(at: place, resultingItemURL: nil) }
                    try f.moveItem(at: new, to: place)
                    open(); return true
                } catch { NSAlert(error: error).runModal() }
            }
        }
        quitOthers()
        return false
    }

    private static func version(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String
    }

    private static func open() {
        let c = NSWorkspace.OpenConfiguration()
        c.arguments = ["--here"]
        c.createsNewApplicationInstance = true      // or macOS answers with this very copy, that is running; the new one ends the others
        NSWorkspace.shared.openApplication(at: place, configuration: c) { _, e in
            DispatchQueue.main.async { if let e { NSAlert(error: e).runModal() }; NSApp.terminate(nil) }
        }
    }

    /// The one opened last stays.
    private static func quitOthers() {
        let me = NSRunningApplication.current, mine = me.launchDate ?? Date()
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter {
            guard $0.processIdentifier != me.processIdentifier else { return false }
            let t = $0.launchDate ?? .distantPast
            return t < mine || (t == mine && $0.processIdentifier < me.processIdentifier)
        }
        others.forEach { $0.terminate() }
        let end = Date() + 1.5
        while others.contains(where: { !$0.isTerminated }), Date() < end { RunLoop.main.run(until: Date() + 0.02) }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    private static let words: [String: [String]] = [
        "en": ["Move Padjust to the Applications folder?", "It then keeps working after the disk is ejected and can open at login.", "Move", "Not Now"],
        "az": ["Padjust Tətbiqlər qovluğuna köçürülsün?", "Onda disk çıxarılandan sonra da işləyir və kompüter açılanda özü başlaya bilir.", "Köçür", "İndi yox"],
        "tr": ["Padjust Uygulamalar klasörüne taşınsın mı?", "Böylece disk çıkarıldıktan sonra da çalışır ve oturum açılınca kendisi başlayabilir.", "Taşı", "Şimdi Değil"],
        "ru": ["Переместить Padjust в папку «Программы»?", "Тогда приложение будет работать и после извлечения диска и сможет открываться при входе.", "Переместить", "Не сейчас"],
        "uk": ["Перемістити Padjust до папки «Програми»?", "Тоді програма працюватиме й після виймання диска та зможе відкриватися під час входу.", "Перемістити", "Не зараз"],
        "de": ["Padjust in den Ordner „Programme“ bewegen?", "Dann funktioniert es auch nach dem Auswerfen des Images und kann bei der Anmeldung starten.", "Bewegen", "Nicht jetzt"],
        "fr": ["Déplacer Padjust dans le dossier Applications ?", "L’app continuera de fonctionner une fois le disque éjecté et pourra s’ouvrir à la connexion.", "Déplacer", "Plus tard"],
        "es": ["¿Mover Padjust a la carpeta Aplicaciones?", "Así seguirá funcionando al expulsar el disco y podrá abrirse al iniciar sesión.", "Mover", "Ahora no"],
        "it": ["Spostare Padjust nella cartella Applicazioni?", "Così continuerà a funzionare dopo l’espulsione del disco e potrà aprirsi al login.", "Sposta", "Non ora"],
        "pt": ["Mover o Padjust para a pasta Aplicativos?", "Assim ele continua funcionando depois de ejetar o disco e pode abrir ao iniciar a sessão.", "Mover", "Agora não"],
        "nl": ["Padjust naar de map Programma’s verplaatsen?", "Dan blijft het werken nadat de schijf is verwijderd en kan het bij het inloggen openen.", "Verplaats", "Niet nu"],
        "pl": ["Przenieść Padjust do folderu Aplikacje?", "Będzie wtedy działać także po wysunięciu dysku i może otwierać się po zalogowaniu.", "Przenieś", "Nie teraz"],
        "ar": ["هل تريد نقل Padjust إلى مجلد التطبيقات؟", "سيستمر عندها في العمل بعد إخراج القرص ويمكنه أن يُفتح عند تسجيل الدخول.", "نقل", "ليس الآن"],
        "ja": ["Padjustを“アプリケーション”フォルダに移動しますか？", "ディスクを取り出した後も使え、ログイン時に開けるようになります。", "移動", "今はしない"],
        "ko": ["Padjust를 응용 프로그램 폴더로 이동하겠습니까?", "디스크를 추출한 후에도 계속 작동하며 로그인할 때 열 수 있습니다.", "이동", "나중에"],
        "zh-Hans": ["将 Padjust 移到“应用程序”文件夹？", "这样推出磁盘后仍可使用，并可在登录时打开。", "移动", "以后"],
    ]
}
