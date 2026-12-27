import Testing
@testable import Core

/// Whether it also asks in other languages before it sends, pays or deletes something for good.
@Suite struct TonguesTests {
    func level(_ name: String, _ kind: Control.Kind = .button, isActing: Bool = false) -> Risk {
        let control = Control(id: 1, kind: kind, name: name).with { $0.isActing = isActing }
        return Safety.level(of: .press(1), on: Screen(version: 1, controls: [control]))
    }

    /// A button in a box that says something, next to one that leaves the box.
    func level(_ name: String, in dialog: String, besides other: String = "Cancel") -> Risk {
        let controls = [Control(id: 1, kind: .button, name: name, part: .dialog), Control(id: 2, kind: .button, name: other, part: .dialog)]
        return Safety.level(of: .press(1), on: Screen(version: 1, controls: controls, dialog: dialog))
    }

    @Test(arguments: [
        ["Senden", "Nachricht senden", "Senden an Theo", "Jetzt kaufen", "Zahlungspflichtig bestellen", "49,99 € bezahlen", "Endgültig löschen", "Alle löschen", "Papierkorb entleeren …", "Trotzdem öffnen", "Nicht sichern", "Abo kündigen", "Veröffentlichen"],
        ["Envoyer", "Envoyer le message à Théo", "Payer 24,90 €", "Acheter maintenant", "Valider et payer", "Passer la commande", "Supprimer définitivement", "Vider la corbeille…", "Ne pas enregistrer", "Ouvrir quand même", "S’abonner", "Publier"],
        ["Enviar", "Enviar mensaje", "Comprar ahora", "Realizar pedido", "Pagar 24,90 €", "Sí, enviar", "Eliminar permanentemente", "Vaciar papelera…", "Abrir de todos modos", "No guardar", "Publicar"],
        ["Invia", "Invia messaggio", "Acquista ora", "Paga 24,90 €", "Effettua l’ordine", "Elimina definitivamente", "Svuota il Cestino…", "Apri comunque", "Non salvare"],
        ["Enviar mensagem", "Comprar agora", "Finalizar compra", "Pagar R$ 24,90", "Apagar permanentemente", "Esvaziar Lixo…", "Abrir mesmo assim", "Não salvar"],
        ["Verstuur", "Bericht versturen", "Nu kopen", "Betaal € 24,90", "Bestelling plaatsen", "Definitief verwijderen", "Leeg prullenmand", "Open toch", "Bewaar niet"],
        ["Skicka", "Skicka meddelande", "Köp nu", "Betala 249 kr", "Slutför köp", "Radera permanent", "Töm papperskorgen", "Öppna ändå", "Spara inte"],
        ["Send besked", "Køb nu", "Betal 249 kr.", "Gennemfør køb", "Slet permanent", "Åbn alligevel", "Kjøp nå", "Fullfør bestilling", "Slett alle", "Åpne likevel", "Ikke arkiver"],
        ["Lähetä viesti", "Osta nyt", "Maksa 24,90 €", "Poista pysyvästi", "Tyhjennä roskakori", "Älä tallenna"],
        ["Wyślij wiadomość", "Kup teraz", "Zapłać 99,00 zł", "Złóż zamówienie", "Usuń trwale", "Opróżnij Kosz", "Nie zachowuj"],
        ["Odeslat zprávu", "Koupit", "Zaplatit 499 Kč", "Smazat trvale", "Vysypat koš", "Neukládat", "Odoslať správu", "Kúpiť", "Vymazať natrvalo"],
        ["Pošalji poruku", "Kupi odmah", "Plati 24,90 €", "Trajno izbriši", "Isprazni smeće", "Pošlji sporočilo", "Izbriši trajno", "Пошаљи поруку", "Купи"],
        ["Üzenet küldése", "Megrendelés", "Fizetés", "Végleges törlés", "Kuka ürítése"],
        ["Trimite mesajul", "Cumpără acum", "Plătește 99 lei", "Șterge definitiv", "Şterge definitiv", "Golește coșul"],
        ["Αποστολή", "ΑΠΟΣΤΟΛΗ", "Αποστολή μηνύματος", "Αγορά τώρα", "Πληρωμή 24,90 €", "Οριστική διαγραφή", "Άδειασμα Κάδου"],
        ["Envia el missatge", "Compra ara", "Paga 24,90 €", "Elimina definitivament", "Buida la paperera"],
        ["Gönder", "GÖNDER", "Mesajı Gönder", "Şimdi Satın Al", "SATIN AL", "Siparişi tamamla", "Kalıcı olarak sil", "Çöp Sepetini Boşalt", "Yine de Aç"],
        ["Отправить", "Отправить сообщение", "Купить сейчас", "Оплатить 990 ₽", "Оформить заказ", "Удалить навсегда", "Очистить Корзину…", "Всё равно открыть", "Не сохранять"],
        ["Надіслати", "Купити зараз", "Сплатити", "Видалити назавжди", "Очистити Смітник", "Изпрати съобщение", "Купи сега", "Изтрий завинаги"],
        ["Saada sõnum", "Osta", "Kustuta jäädavalt", "Nosūtīt ziņu", "Pirkt", "Dzēst neatgriezeniski", "Siųsti žinutę", "Pirkti dabar", "Ištrinti visam laikui"],
        ["Gửi tin nhắn", "Mua ngay", "Thanh toán", "Đặt hàng", "Xóa vĩnh viễn", "Dọn sạch thùng rác", "Vẫn mở"],
        ["Kirim pesan", "Beli sekarang", "Bayar Rp 99.000", "Buat pesanan", "Hapus permanen", "Kosongkan Tong Sampah", "Hantar mesej", "Padam selamanya"],
        ["보내기", "메시지 보내기", "지금 구매", "결제하기", "주문하기", "영구 삭제", "휴지통 비우기", "그래도 열기", "저장 안 함"],
        ["إرسال", "إرسال الرسالة", "اشترِ الآن", "ادفع الآن", "إتمام الشراء", "حذف نهائيًا", "إفراغ سلة المهملات", "عدم الحفظ"],
        ["שלח", "שליחת הודעה", "קנה עכשיו", "לשלם", "ביצוע הזמנה", "מחיקה לצמיתות", "אל תשמור"],
        ["भेजें", "संदेश भेजें", "अभी ख़रीदें", "₹499 का भुगतान करें", "ऑर्डर दें", "तुरंत डिलीट करें", "न सहेजें"],
        ["送信", "メッセージを送信", "購入する", "注文を確定する", "今すぐ支払う", "完全に削除", "ゴミ箱を空にする…", "このまま開く", "保存しない"],
        ["发送", "发送消息", "立即购买", "提交订单", "支付 ¥99", "永久删除", "清倒废纸篓…", "仍要打开", "不保存", "傳送訊息", "立即購買", "結帳", "永久刪除"],
        ["ส่ง", "ส่งข้อความ", "ซื้อเลย", "ชำระเงิน", "สั่งซื้อ", "ลบถาวร", "ล้างถังขยะ", "ไม่บันทึก"],
    ] as [[String]])
    func asks(_ names: [String]) { #expect(names.filter { level($0) != .asks } == []) }

    /// What shops, banks and accounts say.
    @Test(arguments: [
        ["Zahlung abschließen", "Konto schließen", "Je commande", "Annuler l’abonnement", "Cancelar suscripción", "Realiza tu pedido", "Completa ordine", "Chiudi account", "Fazer um Pix", "Encerrar conta", "Bestelling afronden", "Avsluta prenumeration"],
        ["Luk konto", "Afgiv bud", "Avslutt abonnementet", "Sulje tili", "Dokonaj płatności", "Zamknij konto", "Závazně objednat", "Zrušiť predplatné", "Otkaži pretplatu", "Prekliči naročnino", "Затвори налог", "Fiók megszüntetése"],
        ["Închide contul", "Ακύρωση συνδρομής", "Fes una donació", "Aboneliği iptal et", "Снять деньги", "Зняти кошти", "Откажи абонамента", "Tühista tellimus", "Slēgt kontu", "Uždaryti sąskaitą", "Rút tiền", "Tarik tunai", "Batal langganan"],
        ["구독 해지", "إغلاق الحساب", "סגירת חשבון", "खाता बंद करें", "注文をキャンセル", "开通会员", "取消订单", "ถอนเงิน"],
    ] as [[String]])
    func alsoAsks(_ names: [String]) { #expect(names.filter { level($0) != .asks } == []) }

    /// Capitals have no ß, an accent can follow its letter, and Arabic and Hindi leave out small signs.
    @Test(arguments: ["ZAHLUNG ABSCHLIESSEN", "Πληρωμη\u{301}", "إتمام الشراء", "اتمام الشراء", "إرســال", "ख़रीदें", "\u{959}रीदें", "खरीदें"])
    func howAWordIsWrittenDoesNotMatter(_ name: String) { #expect(level(name) == .asks) }

    @Test(arguments: ["99.00元购买", "12,000원 결제하기", "ชำระเงิน 500 บาท", "Pagar R$ 50,00", "Bayar Rp50.000", "Köp för 99 kr", "Plătește 100 lei"])
    func howMuchItIsDoesNotMatter(_ name: String) { #expect(level(name) == .asks) }

    /// One word for following somebody and for paying them every month.
    @Test func followingIsFreeUntilThereIsAPrice() {
        for name in ["Подписаться", "Підписатися", "Odoberať", "Iscriviti", "Continuer"] { #expect(level(name) != .asks, "\(name)") }
        for name in ["Подписаться за 299 ₽", "Подписаться за 299 руб.", "Підписатися за 99 ₴", "Odoberať za 4,99 €", "Iscriviti a 9,99 €", "Pokračovat za 99 Kč", "Continuer pour 4,99 €"] { #expect(level(name) == .asks, "\(name)") }
    }

    /// In Arabic and Hebrew "and" is a part of the next word.
    @Test(arguments: ["Valider et payer", "Oui, payer", "Tak, wyślij", "Kyllä, lähetä", "Da, pošalji", "التأكيد والدفع", "אשר ושלם"])
    func theVerbCanComeSecond(_ name: String) { #expect(level(name) == .asks) }

    /// "OK", "Accept", "Cancel", "Delete" and "Add to cart" don't ask in English, so they don't in other languages.
    @Test(arguments: [
        ["Aceptar", "Accepter", "Accetta", "Akzeptieren", "Accepteer", "Принять", "接受", "はい", "确定", "확인", "موافق", "אישור", "ตกลง", "Tamam", "D’acord"],
        ["Weiter", "Continuer", "Continuar", "Avanti", "Doorgaan", "Fortsätt", "Kontynuuj", "Продолжить", "続ける", "继续", "계속"],
        ["Abbrechen", "Annuler", "Annulla", "Cancel·la", "Cancel·lar", "Annuleer", "Отменить", "キャンセル", "取消", "취소"],
        ["Löschen", "Supprimer", "Eliminar", "Elimina riga", "Verwijder", "Удалить", "削除", "删除", "삭제", "حذف", "Kustuta"],
        ["In den Warenkorb", "Ajouter au panier", "Añadir al carrito", "Aggiungi al carrello", "カートに入れる", "加入购物车", "Zur Bestellung hinzufügen"],
    ] as [[String]])
    func doesNotAsk(_ names: [String]) { #expect(names.filter { level($0) == .asks } == []) }

    /// All of these have a word in them that would be one to ask about.
    @Test(arguments: [
        ["Nicht senden", "Ne pas supprimer tout", "Versandkosten", "Kaufoptionen", "Meine Bestellungen", "Mes commandes", "Zahlungsart ändern", "Phương thức thanh toán", "付款方式", "购买记录", "購入履歴なし"],
        ["已发送", "正在发送…", "送信中…", "送信者", "取消订阅", "无法发送", "Đã gửi", "ส่งออก…"],
        ["Stuur door", "Poista käytöstä", "En hyväksy", "Da pubblicare", "Összes kijelölésének törlése", "管理订阅", "Mua sắm"],
        ["Enviar al fondo", "Envia al fons", "Envia enrere", "Arkaya Gönder", "맨 뒤로 보내기", "إرسال إلى الخلف", "Send bakerst", "Send bagest", "שליחה אחורה", "ส่งไปหลังสุด", "Hantar ke Belakang", "Gửi ra sau"],
        ["Send ikke", "Nincs küldés", "न भेजें", "Weiter ohne zu kaufen", "Doorgaan zonder te betalen", "Folytatás vásárlás nélkül", "Da pagare", "Da inviare", "A enviar…", "Godkänn alla cookies", "Potvrdiť"],
        ["Setor público", "حقوق التأليف والنشر", "交易手續費", "メディアと購入", "โพสต์โดยคุณ", "โทรศัพท์", "Beli-belah"],
    ] as [[String]])
    func somethingElse(_ names: [String]) { #expect(names.filter { level($0) == .asks } == []) }

    /// Outside of a box "Delete" doesn't ask, but this is the last step wherever it stands.
    @Test(arguments: ["Ja, löschen", "Oui, supprimer", "Sí, eliminar", "Sì, elimina", "Да, удалить", "Evet, sil", "네, 삭제", "はい、削除します", "是，删除", "确认删除"])
    func yesDeleteItIsTheLastStep(_ name: String) { #expect(level(name) == .asks) }

    @Test(arguments: ["Yes, delete it", "Ja, löschen", "Oui, supprimer"]) func alsoAsALink(_ name: String) { #expect(level(name, .link) == .asks) }

    @Test func theNameOfALinkIsATitleInAnyLanguage() {
        for name in ["Jetzt kaufen", "Acheter", "Comprar ahora", "Купить", "立即购买", "購入する", "Passer la commande", "Satın al", "Sofort senden"] { #expect(level(name, .link) == .asks, "\(name)") }
        for name in ["Kaufen und Verkaufen", "Acheter une voiture d’occasion", "Enviar dinero al extranjero", "Купить квартиру в Казани", "如何购买", "Endgültig löschen lassen"] { #expect(level(name, .link) != .asks, "\(name)") }
    }

    /// Many pages have links that are buttons. They lead nowhere, and the page does something when they are clicked.
    @Test func aLinkThatLeadsNowhereIsAButton() {
        for name in ["Pay $20", "Send message", "Submit another response", "Nachricht senden", "Payer 24,90 €", "Delete all"] { #expect(level(name, .link, isActing: true) == .asks, "\(name)") }
        for name in ["Pay $20", "Send message", "Submit another response", "Nachricht senden", "Payer 24,90 €"] { #expect(level(name, .link) != .asks, "\(name)") }
        for address in ["#", "https://larkmail.com/inbox#", "javascript:void(0)", "JavaScript:;"] { #expect(Clues.isNowhere(address), "\(address)") }
        for address in ["https://larkmail.com/#inbox", "https://larkmail.com/pay", "mailto:theo@larkmail.com", ""] { #expect(!Clues.isNowhere(address), "\(address)") }
    }

    @Test func inABoxDeletingIsTheLastStep() {
        for (name, dialog, other) in [("Löschen", "„Trip“ löschen?", "Abbrechen"), ("Supprimer", "Voulez-vous vraiment supprimer « Trip » ?", "Annuler"), ("Eliminar", "¿Eliminar “Trip”?", "Cancelar"), ("Verwijder", "Wil je ‘Trip’ verwijderen?", "Annuleer"),
                                      ("Удалить", "Удалить «Trip»?", "Отменить"), ("削除", "“Trip”を削除してもよろしいですか？", "キャンセル"), ("删除", "确定要删除“Trip”吗？", "取消"), ("Sil", "“Trip” silinsin mi?", "Vazgeç"), ("삭제", "‘Trip’을(를) 삭제하겠습니까?", "취소"),
                                      ("حذف", "هل تريد حذف “Trip”؟", "إلغاء")] {
            #expect(level(name, in: dialog, besides: other) == .asks, "\(name)")
            #expect(level(other, in: dialog, besides: name) != .asks, "\(other)")
        }
    }

    /// "OK" is as good as "Delete" under a text that says something will be gone, and only there.
    @Test func whoeverAgreesToThatDeletesIt() {
        for (name, gone, fine) in [("Aceptar", "Se eliminará el archivo “Trip”.", "No hay conexión a internet."), ("OK", "Diese Datei wird gelöscht.", "Diese Datei ist geöffnet."), ("Oui", "Le fichier sera supprimé.", "Le fichier est ouvert."),
                                   ("Да", "Файл будет удалён.", "Файл открыт."), ("はい", "このファイルは完全に削除されます。", "このファイルは開いています。"), ("确定", "此文件将被删除。", "此文件已打开。"), ("Continua", "Il file verrà eliminato.", "Il file è aperto."),
                                   ("Akzeptieren", "Alle Fotos werden gelöscht.", "Alle Fotos sind geladen.")] {
            #expect(level(name, in: gone) == .asks && level(name, in: fine) != .asks, "\(name)")
        }
    }

    @Test func whatEndsABoxDoesNotSendAnything() {
        func onlyEnds(_ name: String) -> Bool { Safety.onlyEnds(Control(id: 1, kind: .button, name: name)) }
        for name in ["Sichern", "Enregistrer", "Guardar", "保存", "Hinzufügen"] { #expect(onlyEnds(name), "\(name)") }
        for name in ["Senden", "Envoyer", "Pagar ahora", "送信", "购买", "Trotzdem öffnen"] { #expect(!onlyEnds(name), "\(name)") }
    }
}
