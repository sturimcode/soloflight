/// What is written on a button that sends something, costs something or deletes something for good, in every language a Mac can be set to besides English, and in some more that the app can hear.
/// Most of it is what macOS writes on its own buttons. The rest is what shops and forms on the web say. A word that means something harmless just as often isn't here: "Ordina" is "Order" in
/// Italian, and it also sorts a list. When a word is missing, the app presses that button without a question, so more of them are always welcome.
enum Tongues {
    private struct Tongue {
        /// Where the word for what a button does stands: "Envoyer un message", "Mesaj Gönder", or both, as in "Senden an" and "Nachricht senden".
        enum Place { case start, end, either }

        let place: Place
        /// What nobody can take back.
        let deeds: String
        /// What takes something away. In a box that is the last step, and together with one of `forGood` nobody gets it back: "Endgültig löschen", "Alle löschen".
        let removes: String, forGood: String
        /// The same as `deeds`, in more than one word: "Papierkorb entleeren".
        let phrases: [String]
        /// These count wherever they stand: "Trotzdem öffnen", "Abrir de todos modos".
        let anywhere: [String]
        /// These only count when nothing else is written there.
        var alone: [String] = []
        /// How a word begins when a text says that something will be gone: "Diese Datei wird gelöscht."
        let gone: String
    }

    private static let all: [Tongue] = [
        // German
        Tongue(place: .either,
               deeds: "senden absenden abschicken versenden einsenden einreichen posten veröffentlichen kaufen bezahlen bestellen abonnieren spenden überweisen leihen ausleihen mieten verlängern stornieren kündigen deinstallieren "
                   + "erlauben zulassen genehmigen autorisieren bestätigen zustimmen anrufen erneuern bieten einzahlen auszahlen anfordern",
               removes: "löschen entfernen", forGood: "endgültig sofort dauerhaft permanent unwiderruflich immer alle alles vollständig account konto ganze ganzen gesamte gesamten laufwerk volume festplatte gerät mac iphone ipad",
               phrases: ["papierkorb entleeren", "papierkorb leeren", "alle zurücksetzen", "alles zurücksetzen", "zur kasse", "jetzt zahlen", "kauf abschließen", "bestellung aufgeben", "bestellung abschließen", "gebot abgeben",
                         "zahlung leisten", "zahlung ausführen", "zahlung abschließen", "überweisung ausführen", "abo abschließen", "abonnement abschließen", "konto schließen", "konto auflösen", "mitgliedschaft beenden",
                         "später zahlen", "geld abheben", "einstellungen zurücksetzen"],
               anywhere: ["trotzdem", "dennoch", "nicht sichern", "nicht speichern", "zahlungspflichtig", "kostenpflichtig"],
               alone: ["zahlen"], gone: "lösch gelösch verloren"),
        // French
        Tongue(place: .start,
               deeds: "envoyer envoyez soumettre publier publiez acheter achetez payer payez commander commandez abonner sabonner mabonner abonnez louer louez renouveler valider finaliser confirmer confirmez approuver autoriser appeler "
                   + "résilier resilier désinstaller desinstaller enchérir jachète",
               removes: "supprimer effacer", forGood: "définitivement definitivement immédiatement immediatement jamais toujours tout tous toutes compte disque contenu volume appareil lappareil mac iphone ipad",
               phrases: ["passer la commande", "passer ma commande", "passer commande", "passer une commande", "poursuivre lenvoi", "faire un don", "ne pas enregistrer", "vider la corbeille", "tout réinitialiser", "tout reinitialiser",
                         "toujours autoriser", "effectuer un paiement", "effectuer le paiement", "effectuer un virement", "effectuer le virement", "retirer de largent", "transférer de largent", "déposer de largent",
                         "placer une enchère", "faire une offre", "je mabonne", "je commande", "je paie", "je valide", "donner maintenant", "annuler labonnement", "annuler mon abonnement", "annuler la commande", "annuler ma commande",
                         "annuler la réservation", "annuler le paiement", "fermer le compte", "clôturer le compte", "demander un remboursement", "demander une course", "demander de largent", "demander un paiement", "poursuivre lajout",
                         "réinitialiser tous"],
               anywhere: ["quand même", "quand meme", "obligation de paiement", "malgré tout"],
               alone: ["achat immédiat"], gone: "supprim effac perdu"),
        // Spanish
        Tongue(place: .start,
               deeds: "enviar envía envia envíe publicar publica comprar compra compre pagar paga pague abonar suscribirse suscribirme suscribir suscríbete suscribete donar alquilar renovar pujar confirmar confirma aprobar autorizar "
                   + "permitir llamar desinstalar desinstala contratar depositar rentar ofertar postear cómpralo compralo",
               removes: "eliminar borrar suprimir", forGood: "permanentemente definitivamente inmediatamente siempre todo todos todas cuenta disco contenido dispositivo mac iphone ipad",
               phrases: ["realizar pedido", "realizar el pedido", "realizar un pedido", "realizar pago", "realizar el pago", "realizar compra", "hacer pedido", "hacer el pedido", "tramitar pedido", "tramitar compra", "finalizar compra",
                         "finalizar la compra", "finalizar pedido", "finalizar el pedido", "pedir ahora", "transferir dinero", "dar autorización", "no guardar", "vaciar papelera", "vaciar la papelera", "restaurar todo",
                         "restablecer todo", "darse de baja", "realiza tu pedido", "realizar tu pedido", "completar compra", "completar pedido", "completar la compra", "hacer un pedido", "cancelar suscripción",
                         "cancelar la suscripción", "cancelar mi suscripción", "cancelar pedido", "cancelar el pedido", "cancelar reserva", "cancelar pago", "cancelar el pago", "cerrar cuenta", "cerrar la cuenta", "cerrar mi cuenta",
                         "darme de baja", "solicitar reembolso", "solicitar pago", "solicitar viaje", "pedir un viaje", "retirar dinero", "hacer una oferta", "hacer una donación", "dona ahora", "hacer transferencia",
                         "hacer una transferencia", "restablecer todos"],
               anywhere: ["de todos modos", "de todas formas", "igualmente", "obligación de pago"],
               alone: ["pedir"], gone: "elimin borrar borrad perder"),
        // Italian
        Tongue(place: .start,
               deeds: "invia inviare pubblica pubblicare acquista acquistare compra comprare paga pagare abbonati noleggia rinnova conferma confermare approva autorizza consenti chiama disdici disinstalla preleva deposita versa",
               removes: "elimina eliminare cancella cancellare rimuovi inizializza inizializzare", forGood: "definitivamente subito adesso immediatamente permanentemente permanente sempre tutto tutti tutte account contenuti disco volume "
                   + "dispositivo dati mac iphone ipad",
               phrases: ["effettua lordine", "effettua ordine", "effettua un ordine", "effettua il pagamento", "effettua pagamento", "completa lordine", "completa lacquisto", "concludi lordine", "inoltra lordine", "ordina ora",
                         "ordina adesso", "ordina e paga", "procedi allacquisto", "vai alla cassa", "trasferisci denaro", "non salvare", "svuota il cestino", "svuota cestino", "ripristina tutto", "completa ordine", "completa acquisto",
                         "procedi con lordine", "procedi allordine", "effettua un pagamento", "annulla abbonamento", "annulla labbonamento", "annulla ordine", "annulla lordine", "annulla prenotazione", "annulla pagamento",
                         "chiudi account", "chiudi conto", "richiedi rimborso", "richiedi corsa", "esegui bonifico", "fai una donazione", "fai unofferta", "vuota il cestino", "vuota cestino", "ripristina tutte"],
               anywhere: ["comunque", "obbligo di pagamento", "obbligo di pagare"],
               alone: ["dona", "dona ora", "dona adesso", "richiedi"], gone: "elimin cancell perder"),
        // Portuguese
        Tongue(place: .start,
               deeds: "enviar envie submeter publicar postar comprar compre pagar pague assinar assine subscrever alugar renovar encomendar encomende confirmar confirme aprovar autorizar permitir concordar concordo desinstalar licitar",
               removes: "apagar eliminar excluir remover", forGood: "permanentemente definitivamente imediatamente sempre tudo todos todas conta disco conteúdo dispositivo mac iphone ipad",
               phrases: ["fazer pedido", "fazer o pedido", "faça seu pedido", "faça a sua encomenda", "finalizar compra", "finalizar a compra", "finalizar pedido", "finalizar encomenda", "concluir compra", "concluir pedido",
                         "concluir encomenda", "fechar pedido", "efetuar pagamento", "efetuar o pagamento", "transferir dinheiro", "fazer uma doação", "não salvar", "nao salvar", "não guardar", "não gravar", "esvaziar lixo",
                         "esvaziar o lixo", "esvaziar lixeira", "esvaziar a lixeira", "redefinir tudo", "repor tudo", "fazer pix", "fazer um pix", "fazer encomenda", "efetuar compra", "fazer pagamento", "fazer um pagamento",
                         "cancelar assinatura", "cancelar subscrição", "cancelar pedido", "cancelar encomenda", "cancelar reserva", "cancelar pagamento", "encerrar conta", "fechar conta", "solicitar viagem", "pedir agora", "doar agora",
                         "fazer doação", "dar lance", "fazer oferta", "fazer transferência", "ligar agora", "redefinir todos", "esvaziar reciclagem", "sacar dinheiro", "sacar agora"],
               anywhere: ["mesmo assim", "obrigação de pagamento", "obrigação de pagar"],
               alone: ["doar", "continuar na mesma", "fechar na mesma"], gone: "apag elimin excluir excluíd perder perdid"),
        // Dutch
        Tongue(place: .either,
               deeds: "verstuur versturen stuur verzend verzenden indienen publiceer publiceren koop kopen betaal betalen bestel bestellen afrekenen abonneer abonneren huur huren doneer doneren overmaken verleng bevestig bevestigen "
                   + "goedkeuren toestaan akkoord opzeggen deïnstalleer verlengen overboeken sturen storten machtigen autoriseer autoriseren deïnstalleren bieden aanvragen",
               removes: "verwijder verwijderen wis wissen", forGood: "definitief onmiddellijk direct permanent altijd voorgoed alle alles hele gehele account schijf installatie overal apparaat mac iphone ipad",
               phrases: ["plaats bestelling", "plaats je bestelling", "plaats een bestelling", "bestelling plaatsen", "plaats reactie", "naar de kassa", "sta toe", "keur goed", "geef machtiging", "leeg prullenmand", "prullenmand legen",
                         "leeg prullenbak", "prullenbak legen", "stel alles opnieuw in", "sta altijd toe", "sta één sessie toe", "sta alle toe", "bestelling afronden", "bestelling voltooien", "aankoop voltooien", "aankoop afronden",
                         "doe een betaling", "abonnement stopzetten", "zeg abonnement op", "bestelling annuleren", "annuleer bestelling", "annuleer betaling", "annuleer abonnement", "account opheffen", "rekening sluiten", "bel nu",
                         "bod plaatsen", "plaats bod", "maak over", "reactie plaatsen", "bericht plaatsen", "prullenbak leegmaken", "herstel alle"],
               anywhere: ["toch", "bewaar niet", "niet bewaren", "niet opslaan", "betalingsverplichting"],
               alone: ["bel", "bellen"], gone: "verwijder gewist verloren"),
        // Swedish
        Tongue(place: .start,
               deeds: "skicka publicera köp köpa betala beställ beställa abonnera prenumerera hyr hyra förnya donera överför bekräfta tillåt auktorisera avinstallera avbeställ skänk begär",
               removes: "radera bort", forGood: "permanent direkt omedelbart alltid alla allt hela konto disk hårddisken innehåll enhet enheten mac iphone ipad kontot",
               phrases: ["lägg upp", "gör inlägg", "slutför köp", "slutför köpet", "slutför beställning", "slutför beställningen", "gör din beställning", "gör en beställning", "lägg beställning", "till kassan", "säg upp",
                         "töm papperskorgen", "återställ alla", "återställ allt", "lägg din beställning", "slutför din beställning", "gör en betalning", "avsluta prenumeration", "avbryt prenumeration", "avsluta konto", "stäng konto",
                         "avbryt beställning", "ring upp", "ring nu", "lägg bud", "ge en gåva", "ta ut pengar", "töm papperskorg", "nollställ alla", "lämna in", "godkänn köp", "godkänn köpet", "godkänn betalning", "godkänn betalningen",
                         "godkänn överföring", "godkänn överföringen", "godkänn beställning", "godkänn beställningen", "godkänn order", "godkänn transaktion", "godkänn begäran", "godkänn inloggning", "godkänn denna", "godkänn den här"],
               anywhere: ["ändå", "spara inte", "betalningsskyldighet"], gone: "rader förlor"),
        // Danish and Norwegian
        Tongue(place: .start,
               deeds: "indsend publicer publiser køb købe kjøp kjøpe betal bestil bestill abonner lej doner forny overfør bekræft bekreft godkend godkjenn tillad tillat enig autoriser afinstaller avinstaller udgiv offentliggør abonnér "
                   + "donér indbetal udbetal opsig anmod avbestill lei leie",
               removes: "slet slett fjern", forGood: "permanent straks umiddelbart altid alltid alle alt hele konto disk disken indhold innhold enhed enhet enheden enheten mac iphone ipad kontoen",
               phrases: ["legg ut", "gennemfør køb", "gennemfør betaling", "fullfør kjøp", "fullfør kjøpet", "fullfør bestilling", "afgiv ordre", "afgiv bestilling", "til kassen", "slet med det samme", "tøm papirkurv", "tøm papirkurven",
                         "nulstil alle", "nulstil alt", "nullstill alle", "nullstill alt", "åpne likevel", "fortsett likevel", "avslutt likevel", "installer likevel", "placer ordre", "gennemfør ordre", "gennemfør bestilling",
                         "gennemfør købet", "afgiv din ordre", "foretag betaling", "foretag en betaling", "annuller abonnement", "annuller ordre", "annuller betaling", "afslut abonnement", "luk konto", "ring op", "ring til",
                         "afgiv bud", "byd nu", "giv et bidrag", "hæv penge", "legg inn bestilling", "legg inn ordre", "fullfør bestillingen", "fullfør betaling", "si opp", "avslutt abonnement", "avslutt abonnementet",
                         "kanseller bestilling", "avslutt konto", "ring opp", "ring nå", "legg inn bud", "gi bud", "gi en gave", "ta ut penger", "be om betaling", "be om refusjon", "legg til likevel", "bruk likevel", "lukk likevel",
                         "del likevel", "flytt likevel", "last inn likevel", "slett likevel"],
               anywhere: ["alligevel", "uansett", "gem ikke", "ikke arkiver", "ikke lagre", "betalingsforpligtelse", "arkiver ikke", "betalingsplikt"],
               alone: ["slå op"], gone: "slett slettes mistes mistet"),
        // Finnish
        Tongue(place: .start,
               deeds: "lähetä postaa julkaise osta maksa tilaa vuokraa uudista lahjoita vahvista hyväksyn salli valtuuta soita kassalle hävitä irtisano",
               removes: "poista tyhjennä", forGood: "pysyvästi välittömästi heti ikuisesti lopullisesti kaikki koko tili levy sisältö asennus laite mac iphone ipad",
               phrases: ["tee tilaus", "tee maksu", "älä tallenna", "tyhjennä roskakori", "nollaa kaikki", "viimeistele tilaus", "viimeistele osto", "suorita maksu", "peruuta tilaus", "peru tilaus", "peru maksu", "lopeta tilaus",
                         "sulje tili", "siirrä rahaa", "nosta rahaa", "tee tarjous", "pyydä hyvitystä", "pyydä maksua"],
               anywhere: ["kuitenkin", "silti", "maksuvelvoitteinen", "joka tapauksessa"], gone: "poist menet"),
        // Polish
        Tongue(place: .start,
               deeds: "wyślij wysyłaj opublikuj publikuj kup kupić kupuję wykup zapłać płacę zamów zamawiam subskrybuj zasubskrybuj wypożycz wynajmij odnów wpłać potwierdź zatwierdź zgadzam pozwól pozwalaj zezwól zezwalaj autoryzuj "
                   + "odinstaluj spłać zadzwoń przelej wypłać licytuj potwierdzam wesprzyj zażądaj",
               removes: "usuń skasuj wymaż", forGood: "trwale natychmiast zawsze wszystko wszystkie cały całą konto dysk zawartość całkowicie bezpowrotnie urządzenie mac iphone ipad",
               phrases: ["prześlij formularz", "złóż zamówienie", "nie zachowuj", "nie zapisuj", "opróżnij kosz", "wyzeruj wszystko", "zawsze pozwalaj", "zawsze zezwalaj", "sfinalizuj zakup", "finalizuj zakup", "finalizuj zamówienie",
                         "dokonaj płatności", "anuluj subskrypcję", "anuluj zamówienie", "anuluj płatność", "zrezygnuj z subskrypcji", "zamknij konto", "poproś o zwrot", "poproś o płatność", "wykonaj przelew", "złóż ofertę",
                         "przekaż darowiznę", "złóż wniosek", "resetuj wszystko", "wyzeruj wszystkie", "przedłuż subskrypcję"],
               anywhere: ["mimo to", "mimo wszystko", "obowiązkiem zapłaty"],
               alone: ["prześlij"], gone: "usun skasow wymaz utrac"),
        // Czech and Slovak
        Tongue(place: .start,
               deeds: "odeslat odoslať poslat poslať pošlete pošlite zveřejnit zverejniť publikovat publikovať koupit kúpiť kupte kúpte zakoupit zakúpiť přikoupit prikúpiť zaplatit zaplatiť objednat objednať objednejte objednajte "
                   + "předplatit predplatiť předplaťte predplaťte vypůjčit požičať pronajmout přispět prispieť darovat darovať potvrdit schválit schváliť souhlasím súhlasím povolit povoliť autorizovat autorizovať zavolat zavolať "
                   + "odinstalovat odinštalovať neukládat neukladať volat půjčit přihodit souhlasit zažádat volať prenajať prihodiť súhlasiť uverejniť",
               removes: "smazat vymazat vymazať odstranit odstrániť zmazať", forGood: "trvale trvalo natrvalo ihned ihneď okamžitě okamžite navždy vše všechno všechny všetko všetky celý celou účet disk data obsah zařízení zariadenie mac "
                   + "iphone ipad",
               phrases: ["zadejte objednávku", "vytvorte objednávku", "dokončit objednávku", "dokončiť objednávku", "dokončit nákup", "dokončiť nákup", "vysypat koš", "vysypať kôš", "obnovit vše", "resetovať všetky", "resetovať všetko",
                         "vždy povolit", "závazně objednat", "provést platbu", "zrušit předplatné", "zrušit objednávku", "zrušit účet", "zrušit platbu", "obnovit předplatné", "prodloužit předplatné", "převést peníze", "podat nabídku",
                         "podat žádost", "požádat o platbu", "požádat o vrácení", "vyprázdnit koš", "resetovat vše", "resetovat všechna", "vždy povoliť", "záväzne objednať", "uskutočniť platbu", "zrušiť predplatné", "zrušiť objednávku",
                         "zrušiť účet", "zrušiť platbu", "obnoviť predplatné", "predĺžiť predplatné", "previesť peniaze", "podať žiadosť", "požiadať o platbu", "vyprázdniť kôš", "potvrdiť objednávku", "potvrdiť nákup",
                         "potvrdiť platbu", "potvrdiť prevod"],
               anywhere: ["přesto", "aj tak", "napriek tomu", "i tak", "zavazující k platbě", "neuložiť", "povinnosťou platby"], gone: "smaz smaž vymaz vymaž odstran odstrán ztrat stratí"),
        // Croatian, Slovenian and Serbian
        Tongue(place: .start,
               deeds: "šalji pošalji pošaljite pošlji pošljite oddaj oddajte пошаљи objavi објави kupi kupite купи nakup plati plaćam plačaj плати naruči naroči naročite наручи pretplati pretplatite претплати unajmi posudi izposodi "
                   + "izposoja doniraj daruj донирај potvrdi potvrdite potrdi потврди odobri одобри dozvoli dovoli ovlasti pooblasti slažem strinjam soglašam nazovi pokliči deinstaliraj poruči poručite naručite isplati uplati iznajmi "
                   + "licitiraj dopusti autoriziraj podnesi objavite donirajte najemi nakaži поручи поручите наручите исплати уплати изнајми поднеси дозволите потврдите пошаљите деинсталирај",
               removes: "obriši izbriši brisanje ukloni odstrani обриши избриши уклони", forGood: "odmah takoj trajno zauvijek zauvek sve vse vseh celotno račun nalog disk sadržaj vsebino uređaj napravo одмах трајно заувек све налог mac "
                   + "iphone ipad",
               phrases: ["ispunite narudžbu", "dovrši narudžbu", "dovrši kupnju", "završi kupnju", "završi kupovinu", "zaključi nakup", "nemoj spremiti", "ne spremaj", "ne shrani", "ne čuvaj", "isprazni smeće", "izprazni koš",
                         "resetiraj sve", "ponastavi vse", "uvijek dozvoli", "uvijek dopusti", "završi narudžbu", "završi porudžbinu", "obavi uplatu", "obavi plaćanje", "otkaži pretplatu", "otkaži narudžbu", "otkaži porudžbinu",
                         "zatvori račun", "zatvori nalog", "obnovi pretplatu", "produži pretplatu", "daj ponudu", "prenesi novac", "zatraži povrat", "zatraži plaćanje", "isprazni koš", "isprazni otpad", "uvek dozvoli", "predaj zahtjev",
                         "vedno dovoli", "zaključi naročilo", "dokončaj nakup", "izvedi plačilo", "prekliči naročnino", "prekliči naročilo", "prekliči plačilo", "zapri račun", "obnovi naročnino", "podaljšaj naročnino", "prenesi denar",
                         "zahtevaj vračilo", "izprazni smeti", "увек дозволи", "заврши куповину", "откажи претплату", "откажи поруџбину", "затвори налог", "ресетуј све", "испразни отпад", "испразни корпу"],
               anywhere: ["svejedno", "vseeno", "obvezom plaćanja", "ipak", "kljub temu", "obveznostjo plačila", "ипак", "не чувај", "немој сачувати"], gone: "obris obriš izbris izbriš izgub обрис обриш избрис избриш"),
        // Hungarian
        Tongue(place: .either,
               deeds: "küldés elküldés elküldöm beküldés közzététel megvásárlás megvásárlása vásárlás vásárlása fizetés kifizetés megrendelés megrendelése megrendelem rendelés előfizetés feliratkozás kölcsönzés adományozás átutalás "
                   + "jóváhagyás megerősítés engedélyezés engedélyez megveszem megvásárlom fizetek kifizetem előfizetek megerősítem elküld kifizetése megerősítése befizetés benyújtás megújítás licitálás licitálok adományozok utalás "
                   + "igénylés kérelmezés",
               removes: "törlés törlése eltávolítás eltávolítása törlöm", forGood: "végleges végleg azonnal azonnali összes mind minden teljes fiók fiókom lemez eszköz mac iphone ipad örökre véglegesen",
               phrases: ["kuka ürítése", "lomtár ürítése", "összes visszaállítása", "fiók megszüntetése"],
               anywhere: ["küldése", "elküldése", "beküldése", "mindenképp", "mindenképpen", "ennek ellenére", "mentés mellőzése", "mentés nélkül", "ne mentse", "nincs mentés"],
               alone: ["hívás"], gone: "töröl törl elvesz elvész"),
        // Romanian
        Tongue(place: .start,
               deeds: "trimite trimiteți trimitere postează postați postare publică publicați cumpără cumpărați plătește plătiți comandați abonează abonați închiriază închiriați donează donați reînnoiește reînnoiți confirmă confirmați "
                   + "aprobă aprobați permite permiteți autorizează autorizați dezinstalează dezinstalați cumpara plateste aboneaza inchiriaza doneaza reinnoieste dezinstaleaza apelați apelează sunați reziliază transferă transferați "
                   + "licitează",
               removes: "șterge ștergeți ștergere ștergerea elimină eliminați", forGood: "definitiv imediat permanent totdeauna tot toate tuturor integrală cont contul disc discul conținutul dispozitiv dispozitivul mac iphone ipad",
               phrases: ["comandă acum", "plasează comanda", "plasați comanda", "plasați o comandă", "finalizează comanda", "finalizați comanda", "sunt de acord", "nu salva", "nu salvați", "golește coșul", "goliți coșul",
                         "resetează tot", "resetați tot", "permise întotdeauna", "comanda acum", "plaseaza comanda", "finalizeaza comanda", "finalizează achiziția", "finalizare comandă", "efectuați o plată", "efectuează plata",
                         "anulează abonamentul", "anulează comanda", "renunță la abonament", "închide contul", "solicitați rambursarea", "retrage bani", "fă o ofertă", "resetează toate"],
               anywhere: ["oricum", "obligația de plată", "obligație de plată"],
               alone: ["comandă", "sună", "depune"], gone: "șterg pierd"),
        // Greek
        Tongue(place: .start,
               deeds: "αποστολή υποβολή ανάρτηση δημοσίευση αγορά αγοράστε πληρωμή πληρώστε παραγγελία παραγγείλτε παραγγείλετε συνδρομή ενοικίαση δωρεά στείλτε επιβεβαίωση έγκριση επιτρέπεται επιτρέπονται εξουσιοδότηση απεγκατάσταση "
                   + "αγόρασε παράγγειλε πλήρωσε καλέστε δωρίστε κατάθεση",
               removes: "διαγραφή σβήσιμο αφαίρεση", forGood: "οριστικά οριστική άμεση αμέσως πάντα όλων όλου όλα λογαριασμού δίσκου συσκευής μόνιμα μόνιμη mac iphone ipad",
               phrases: ["ολοκλήρωση παραγγελίας", "ολοκλήρωση αγοράς", "να επιτρέπεται", "να επιτραπεί", "να μην αποθηκευτεί", "να μη γίνει αποθήκευση", "άδειασμα κάδου", "επαναφορά όλων", "πάντα να επιτρέπεται", "πάντα αποδοχή",
                         "πραγματοποίηση πληρωμής", "ακύρωση συνδρομής", "ακύρωση παραγγελίας", "ακύρωση πληρωμής", "κλείσιμο λογαριασμού", "κάντε δωρεά", "κάντε μια δωρεά", "μεταφορά χρημάτων", "ανανέωση συνδρομής", "ανάληψη χρημάτων",
                         "εκκένωση κάδου", "άδειασμα του κάδου"],
               anywhere: ["οπωσδήποτε", "ούτως ή άλλως", "χωρίς αποθήκευση", "μη αποθήκευση"],
               alone: ["κλήση", "ανάληψη"], gone: "διαγρ σβησ χαθ"),
        // Catalan
        Tongue(place: .start,
               deeds: "envia publica compra comprar paga pagar encarrega lloga renova subscriu confirma aprova autoritza permet truca trucar transfereix diposita licita llogar",
               removes: "elimina esborra suprimeix", forGood: "definitivament immediatament sempre tot tots totes compte disc continguts dispositiu mac iphone ipad permanentment",
               phrases: ["fes la comanda", "finalitza la compra", "finalitza la comanda", "tramita la comanda", "fes un donatiu", "no desis", "buida la paperera", "restableix ho tot", "desinstal la", "fer la comanda",
                         "finalitzar compra", "fes un pagament", "tanca el compte", "sol licita", "retira diners", "fes una oferta", "fes una donació", "dona ara", "buidar la paperera"],
               anywhere: ["de tota manera", "de totes maneres", "igualment", "obligació de pagament", "no ho desis", "no desar", "no guardis"], gone: "elimin esborr perdr"),
        // Turkish
        Tongue(place: .end,
               deeds: "gönder gönderin yayımla yayınla öde kirala onayla onaylıyorum yetkilendir kaydetme ödeyin bağışla",
               removes: "sil silin kaldır", forGood: "hemen kalıcı tümünü hepsini tüm tamamen hesabı hesabımı diski aygıtı cihazı sonsuza maci iphoneu ipadi",
               phrases: ["satın al", "satın alın", "hemen al", "şimdi al", "ödeme yap", "ödemeyi tamamla", "alışverişi tamamla", "siparişi tamamla", "sipariş ver", "siparişini ver", "siparişinizi verin", "bağış yap", "abone ol",
                         "abone olun", "izin ver", "yüklemeyi kaldır", "çöp sepetini boşalt", "çöpü boşalt", "tümünü sıfırla", "siparişi ver", "satın almayı tamamla", "ödeme yapın", "bilet al", "hemen ara", "şimdi ara",
                         "aboneliği iptal et", "siparişi iptal et", "üyeliği iptal et", "hesabı kapat", "talep et", "teklif ver", "para çek", "para yatır", "havale yap", "aboneliği yenile", "çöp kutusunu boşalt", "tüm ayarları sıfırla"],
               anywhere: ["yine de"], gone: "silin kaybol"),
        // Russian
        Tongue(place: .start,
               deeds: "отправить отправьте отправлять послать опубликовать публиковать купить оплатить заплатить заказать арендовать продлить пожертвовать подтвердить одобрить разрешить согласен согласна авторизовать позвонить разрешать "
                   + "подтверждаю предзаказать согласиться",
               removes: "удалить стереть", forGood: "навсегда немедленно сразу безвозвратно окончательно все весь всю диск данные контент аккаунт учетную устройство mac iphone ipad",
               phrases: ["оформить заказ", "оформить подписку", "разместите заказ", "разместить заказ", "сделать заказ", "внести оплату", "перевести деньги", "взять напрокат", "очистить корзину", "сбросить все", "всегда разрешать",
                         "завершить покупку", "завершить заказ", "оформить покупку", "оформить предзаказ", "совершить платеж", "отменить подписку", "отменить заказ", "отменить платеж", "закрыть счет", "закрыть аккаунт",
                         "запросить возврат", "запросить платеж", "запросить оплату", "сделать ставку", "сделать пожертвование", "вывести средства", "снять деньги", "подать заявку", "вызвать такси"],
               anywhere: ["все равно", "не сохранять"],
               alone: ["разместить"], gone: "удал стерт потер"),
        // Ukrainian and Bulgarian
        Tongue(place: .start,
               deeds: "надіслати надсилати надішліть відправити відправляти передати послати слати изпрати изпращане опублікувати відіслати публикувай публикуване купити придбати купи закупи сплатити оплатити заплатити плати замовити "
                   + "поръчай абонирай орендувати пожертвувати дари підтвердити потвърди потвърждаване дозволити разреши схвалити одобри погоджуюсь погоджуюся авторизувати зателефонувати подзвонити деінсталювати дозволяти передплатити "
                   + "переказати погодитися погодитись купете поръчайте платете потвърдете изпратете разрешаване разрешете позволи позволяване одобряване абониране абонирайте поднови подновяване дарете наеми наддавай депозирай подай "
                   + "обади заяви деинсталиране деинсталирай",
               removes: "видалити вилучити стерти изтрий изтриване премахни", forGood: "назавжди негайно остаточно всі все весь всю диск дані контент акаунт обліковий пристрій завинаги веднага незабавно окончателно всички всичко акаунта "
                   + "устройството mac iphone ipad",
               phrases: ["створити допис", "оформити замовлення", "зробіть замовлення", "зробити замовлення", "розмістити замовлення", "поновити підписку", "взяти напрокат", "очистити смітник", "очистити кошик", "изпразни кошчето",
                         "скинути всі", "скинути все", "завжди дозволяти", "завершити покупку", "завершити замовлення", "оформити підписку", "зробити платіж", "скасувати підписку", "скасувати замовлення", "скасувати платіж",
                         "закрити рахунок", "подати запит", "подати заявку", "зняти кошти", "зробити ставку", "зробити пожертву", "спорожнити смітник", "подовжити підписку", "винаги разрешавай", "винаги позволявай", "направи поръчка",
                         "завърши поръчката", "завършване на поръчката", "плащане сега", "откажи абонамента", "прекрати абонамента", "откажи поръчката", "преведи пари", "направи дарение", "изпразване на кошчето", "нулирай всички"],
               anywhere: ["все одно", "усе одно", "въпреки това", "не зберігати", "не запазвай", "все таки", "задължение за плащане", "без запазване"],
               alone: ["виклик", "подати", "обаждане"], gone: "видал втрат изтри загуб"),
        // Estonian, Latvian and Lithuanian
        Tongue(place: .start,
               deeds: "saada postita avalda telli tellin anneta kinnita luba nõustun sūtīt nosūtīt iesniegt publicēt pirkt maksāt apmaksāt pasūtīt abonēt īrēt ziedot apstiprināt atļaut piekrītu siųsti pateikti skelbti paskelbti pirkti "
                   + "mokėti apmokėti užsakyti prenumeruoti nuomoti aukoti patvirtinti leisti sutinku kinnitage makske saatke helista taotle pikenda laenuta volita desinstalli samaksāt zvanīt pieprasīt pārskaitīt iemaksāt pagarināt "
                   + "nomāt solīt autorizēt atinstalēt sumokėti skambinti paskambinti prašyti pervesti pratęsti paaukoti publikuoti išsinuomoti nuomotis įgalioti išdiegti",
               removes: "kustuta eemalda dzēst noņemt ištrinti šalinti pašalinti izdzēst naikinti", forGood: "jäädavalt kohe kõik konto neatgriezeniski uzreiz visu visus kontu visam nedelsiant viską paskyrą mac iphone ipad lõplikult "
                   + "pavisam",
               phrases: ["ära salvesta", "vormista tellimus", "tühjenda prügikast", "veikt pasūtījumu", "iztukšot atkritni", "išvalyti šiukšlinę", "lõpeta ost", "tühista tellimus", "lõpeta tellimus", "sulge konto", "kanna üle",
                         "kiida heaks", "tee pakkumine", "tühjenda prügikorv", "lähtesta kõik", "vienmēr atļaut", "noformēt pasūtījumu", "pabeigt pirkumu", "pabeigt pasūtījumu", "atcelt abonementu", "atcelt pasūtījumu",
                         "atcelt maksājumu", "slēgt kontu", "atjaunot abonementu", "iztukšot miskasti", "atiestatīt visu", "atiestatīt visus", "visada leisti", "baigti pirkimą", "užbaigti pirkimą", "užbaigti užsakymą",
                         "atšaukti prenumeratą", "atšaukti užsakymą", "atšaukti mokėjimą", "nutraukti prenumeratą", "uždaryti paskyrą", "uždaryti sąskaitą", "panaikinti paskyrą", "siūlyti kainą", "atnaujinti prenumeratą",
                         "ištuštinti šiukšliadėžę", "ištuštinti šiukšlinę", "esita tellimus", "esita taotlus", "esita avaldus"],
               anywhere: ["siiski", "nesaglabāt", "neįrašyti", "nesaugoti", "vis tiek", "maksekohustusega", "ikkagi", "pienākumu maksāt", "tomēr", "tik un tā", "jebkurā gadījumā", "įsipareigojimu apmokėti", "pareiga sumokėti",
                         "neišsaugoti"],
               alone: ["osta", "rendi"], gone: "kustut dzēs ištrin"),
        // Vietnamese
        Tongue(place: .start,
               deeds: "gửi mua thuê",
               removes: "xóa xoá", forGood: "vĩnh ngay tất khoản đĩa mac iphone ipad",
               phrases: ["thanh toán", "đặt hàng", "đặt mua", "đăng bài", "đăng ngay", "đăng tin", "đăng lên", "đăng trên", "xuất bản trên", "gia hạn", "quyên góp", "chuyển tiền", "chuyển khoản", "cho phép", "đồng ý", "phê duyệt",
                         "chấp thuận", "cấp phép", "xác nhận", "gỡ cài đặt", "dọn sạch thùng rác", "đặt lại tất cả", "vẫn gửi", "vẫn mở", "vẫn tiếp tục", "vẫn cài đặt", "vẫn thoát", "luôn cho phép", "hoàn tất đơn hàng",
                         "hoàn tất đặt hàng", "hoàn tất mua hàng", "tiến hành thanh toán", "tiến hành đặt hàng", "trả tiền", "thực hiện thanh toán", "hủy đơn hàng", "huỷ đơn hàng", "hủy gói đăng ký", "hủy thanh toán", "đóng tài khoản",
                         "yêu cầu hoàn tiền", "rút tiền", "đấu giá", "đặt giá thầu", "ủy quyền", "nộp đơn", "đặt xe", "làm trống thùng rác", "hủy đăng ký gói", "uỷ quyền", "huỷ gói đăng ký", "huỷ thanh toán", "vẫn xóa", "vẫn xoá",
                         "vẫn thêm", "vẫn đóng", "vẫn chia sẻ", "vẫn lưu", "vẫn tải", "vẫn di chuyển", "vẫn chạy", "vẫn đăng", "vẫn sử dụng", "vẫn kết nối"],
               anywhere: ["không lưu"],
               alone: ["đăng", "xuất bản", "gọi"], gone: "xóa xoá"),
        // Indonesian and Malay
        Tongue(place: .start,
               deeds: "kirim kirimkan hantar posting siar terbitkan beli bayar sewa berlangganan langgan perpanjang donasikan derma izinkan benarkan setuju setujui luluskan konfirmasi konfirmasikan copot nyahpasang lunasi publikasikan "
                   + "panggil siarkan bida serah serahkan",
               removes: "hapus padam padamkan hapuskan", forGood: "permanen segera selamanya kekal selama semua akun akaun disk cakera perangkat peranti mac iphone ipad",
               phrases: ["sahkan pesanan", "sahkan pembayaran", "lakukan pemesanan", "buat pesanan", "pesan sekarang", "jangan simpan", "kosongkan tong sampah", "kosongkan sampah", "atur ulang semua", "reset semua", "hapus instalan",
                         "segera kirim", "tetap kirim", "tetap buka", "tetap lanjutkan", "tetap instal", "selalu izinkan", "selesaikan pesanan", "selesaikan pembelian", "lakukan pembayaran", "tetap tutup", "tetap tambah",
                         "tetap bagikan", "tetap pindahkan", "tetap muat", "batalkan langganan", "batalkan pesanan", "batalkan pembayaran", "tutup akun", "minta pengembalian dana", "minta pembayaran", "donasi sekarang", "tarik tunai",
                         "tarik dana", "perbarui langganan", "sentiasa benarkan", "sahkan pembelian", "buat bayaran", "teruskan juga", "buka juga", "keluar juga", "tambah juga", "pasang juga", "guna juga", "kongsi juga", "alihkan juga",
                         "batalkan bayaran", "batal langganan", "tutup akaun", "mohon bayaran balik", "minta bayaran balik", "keluarkan wang", "pindahkan wang", "perbaharui langganan", "set semula semua", "tetapkan semula semua",
                         "setor tunai", "setor uang", "setor dana"],
               anywhere: [],
               alone: ["sahkan", "donasi", "otorisasi"], gone: "hapus dihapus padam dipadam hilang"),
        // Korean
        Tongue(place: .end,
               deeds: "보내기 전송 전송하기 발송 제출 제출하기 게시 게시하기 등록하기 발행 발행하기 구입 구입하기 구매 구매하기 결제 결제하기 송금 송금하기 이체 이체하기 구독하기 대여 대여하기 기부 기부하기 후원하기 주문하기 갱신 허용 허용하기 동의 동의하기 승인 승인하기 바로구매 바로구매하기 즉시구매 지불 지불하기 전화하기 통화하기 탈퇴하기 해지하기 신청하기 입찰 입찰하기 출금 출금하기 입금하기",
               removes: "삭제 삭제하기 지우기 제거", forGood: "즉시 영구 영구적으로 완전히 모두 모든 전체 계정 디스크 기기 mac iphone ipad",
               phrases: ["저장 안 함", "저장하지 않음", "휴지통 비우기", "모두 재설정", "주문 확정", "구매 확정", "전화 걸기", "구독 해지", "구독 취소하기", "주문 취소", "결제 취소", "회원 탈퇴", "결제 요청", "환불 요청", "무시하고 계속", "동의하고 계속", "동의하고 계속하기", "이체 확인", "설치 제거", "모든 설정 재설정", "전체 초기화"],
               anywhere: ["그래도"],
               alone: ["요청하기", "등록", "주문", "구독"], gone: "삭제 지워 지우 손실"),
        // Arabic
        Tongue(place: .start,
               deeds: "إرسال الإرسال ارسال أرسل نشر النشر شراء الشراء اشتر اشتري دفع الدفع ادفع اشتراك الاشتراك اشترك استئجار تجديد تبرع تأكيد موافقة أوافق السماح سماح تخويل إيداع انشر استأجر",
               removes: "حذف الحذف مسح المسح إزالة", forGood: "فورا نهائيا نهائي للأبد الكل جميع كل كافة حساب الحساب القرص الجهاز mac iphone ipad",
               phrases: ["إتمام الطلب", "إتمام الشراء", "إجراء طلب", "قم بإجراء طلبك", "اطلب الآن", "عدم الحفظ", "إفراغ سلة المهملات", "إعادة تعيين الكل", "إلغاء التثبيت", "إتمام عملية الشراء", "إتمام الدفع", "إجراء دفعة", "إلغاء الطلب",
                         "إلغاء الدفعة", "إغلاق الحساب", "طلب استرداد", "طلب رحلة", "طلب الموافقة", "تحويل الأموال", "سحب الأموال", "تحويل إلى البنك", "تقديم الطلب", "تقديم عرض", "إفراغ المهملات", "إزالة التثبيت", "إعادة تعيين جميع",
                         "اتصل الآن", "أكد الطلب", "أكد الدفع", "أكد الشراء"],
               anywhere: ["على أي حال", "على أية حال", "لا تحفظ"],
               alone: ["اطلب", "اتصل", "أكد"], gone: "حذف الحذف مسح"),
        // Hebrew
        Tongue(place: .start,
               deeds: "שליחה שליחת שלח שלחו פרסום פרסם רכישה רכישת קנייה קניה לרכוש לקנות קנה קנו תשלום שלם לשלם לשכור לתרום תרומה לקופה אשר לרכישה להזמנה הזמינו חיוג לחייג חייג התקשר להתקשר הגש הגשה הגשת הפקדה תרום תרמו לתרומה לשלוח",
               removes: "מחיקה מחיקת מחק למחוק הסרה הסרת הסר", forGood: "מיידית מיד לצמיתות הכול הכל כל כולם כולן החשבון חשבון הכונן המכשיר mac iphone ipad",
               phrases: ["בצע הזמנה", "ביצוע הזמנה", "השלמת הזמנה", "השלמת רכישה", "לא לשמור", "אל תשמור", "ריקון הפח", "ריקון פח האשפה", "איפוס הכול", "איפוס הכל", "הסרת ההתקנה", "אישור הזמנה", "אישור תשלום", "אישור רכישה",
                         "השלם רכישה", "השלם הזמנה", "רכוש עכשיו", "רכשו עכשיו", "ביצוע תשלום", "ביטול מנוי", "בטל מנוי", "ביטול הזמנה", "בטל הזמנה", "ביטול התשלום", "סגירת חשבון", "סגור חשבון", "בקש החזר", "בקשת תשלום", "הצע מחיר",
                         "העברת כספים", "העבר כסף", "משיכת כספים", "הסר התקנה", "הסרת התקנה", "רוקן את", "רוקן סל", "ריקון סל", "אפס הכל", "אפס את כל", "חידוש מנוי", "חידוש המנוי"],
               anywhere: ["בכל זאת", "ללא שמירה"],
               alone: ["הזמן", "הזמן עכשיו", "מסכים", "מסכימה", "אני מסכים", "אני מסכימה", "הרשאה קבועה", "אישור קבוע", "פעם אחת", "לתשלום", "בקשה"], gone: "מחק יימחק תימחק ימחק יאבד"),
        // Hindi
        Tongue(place: .end,
               deeds: "भेजें ख़रीदें खरीदें सहमत",
               removes: "डिलीट हटाएँ हटाएं मिटाएँ मिटाएं", forGood: "स्थायी हमेशा तुरंत सभी खाता डिस्क वॉल्यूम कॉन्टेंट डेटा mac iphone ipad",
               phrases: ["भुगतान करें", "सबमिट करें", "सब्मिट करें", "पोस्ट करें", "प्रकाशित करें", "सब्सक्राइब करें", "किराए पर लें", "नवीनीकृत करें", "दान करें", "ऑर्डर दें", "ऑर्डर करें", "अनुमति दें", "पुष्टि करें", "अनुमोदित करें",
                         "अधिकृत करें", "अनइंस्टॉल करें", "रद्दी ख़ाली करें", "सभी रीसेट करें", "पेमेंट करें", "पे करें", "कन्फ़र्म करें", "कन्फर्म करें", "ऑर्डर प्लेस करें", "खरीदारी पूरी करें", "चेकआउट करें", "जमा करें", "कॉल करें",
                         "सदस्यता रद्द करें", "ऑर्डर रद्द करें", "भुगतान रद्द करें", "खाता बंद करें", "अनुरोध करें", "ट्रांसफ़र करें", "ट्रांसफर करें", "पैसे निकालें", "सदस्यता लें", "रिन्यू करें", "दान दें", "बोली लगाएं", "बोली लगाएँ",
                         "स्वीकृति दें", "मंज़ूरी दें", "पब्लिश करें", "ट्वीट करें", "ट्रैश खाली करें", "रद्दी खाली करें", "सभी सेटिंग रीसेट करें"],
               anywhere: ["फिर भी", "सेव न करें", "सहेजें नहीं", "न सहेजें"],
               alone: ["दर्ज करें", "भुगतान"], gone: "डिलीट मिटा हटा"),
    ]

    /// Japanese, Chinese and Thai have no spaces, so there it counts how a name ends or begins.
    private static let endings = list("送信 送信する 送る 提出 提出する 投稿 投稿する 公開 公開する 購入 購入する 買う 支払う 支払い 注文 注文する 注文を確定 注文を確定する レジに進む レンタル レンタルする 寄付 寄付する 送金 送金する サブスクリプションに登録 サブスクリプション登録 発信 許可 許可する 承認 承認する 同意 同意する 同意します 保存しない ゴミ箱を空にする すべてをリセット "
        + "アンインストール 发送 傳送 送出 提交 发布 發佈 發布 发表 發表 购买 購買 付款 支付 结账 結帳 结算 結算 下单 下單 下订单 订购 訂購 订阅 訂閱 租借 续期 续订 續訂 续费 續費 捐款 捐赠 捐贈 转账 轉帳 允许 允許 同意 批准 核准 授权 授權 确认订单 確認訂單 不保存 不儲存 注销账号 注销账户 清倒废纸篓 清空废纸篓 清空回收站 清空垃圾桶 卸载 解除安裝 全部还原 重置全部 確定する 決済する 申し込む 申込む "
        + "支払いをする 電話をかける 電話する 通話する 解約する 退会 退会する 注文をキャンセル サブスクリプションをキャンセル 予約をキャンセル リクエストする をリクエスト 申請する 依頼する 入札 入札する 振り込む 振込する 出金する 入金する 寄付をする 定期購読する 契約する ポストする ツイートする ごみ箱を空にする アンインストールする 全削除 すべてリセット 設定をリセット 支払いを依頼 返金を依頼 購入を確定する 去买单 租用 呼叫 "
        + "拨打 打电话 申请 申請 出价 出價 竞拍 競標 汇款 匯款 提现 提現 取款 续约 續約 开通会员 发帖 发推 發文 张贴 張貼 刊登 發送 撥打 打電話 关闭账户 關閉帳戶 不存储 清空垃圾箱 清空垃圾筒 清空資源回收筒 移除安裝 重置所有设置 还原所有设置 重置所有設定 重設所有設定 全部重置 全部重設 下訂單 去買單 允许一次 允許一次 允许所有 允許全部 立即还款 立即還款")
    private static let beginnings = list("このまま 发送 傳送 提交 送出 发布 發佈 發布 购买 購買 订购 訂購 租借 支付 贈送 赠送 抹掉 卸载 解除安裝 仍要 仍然 強制打開 強制繼續 強制安裝 ส่ง โพสต์ เผยแพร่ ซื้อ สั่งซื้อ สั่งทำรายการ ชำระ จ่าย สมัคร เช่า ต่ออายุ บริจาค โอนเงิน ยืนยัน อนุญาต ไม่บันทึก "
        + "ไม่ต้องบันทึก ล้างถังขยะ รีเซ็ตทั้งหมด ถอนการติดตั้ง ลบข้อมูล そのまま 同意して 強制關閉 強制加入 強制搬移 強制載入 致电 致電 拨打 撥打 同意并 同意並 仍添加 仍退出 仍关闭 強制開啟 強制移動 強制共享 สั่งสินค้า ทำการสั่งซื้อ ดำเนินการชำระเงิน โทร ยกเลิกคำสั่งซื้อ ยกเลิกการสมัครสมาชิก "
        + "ยกเลิกการชำระเงิน ปิดบัญชี ขอเงินคืน ขอรับเงินคืน เรียกรถ อนุมัติ ถอนเงิน ฝากเงิน เสนอราคา ประมูล เทถังขยะ รีเซ็ตการตั้งค่าทั้งหมด 订阅以 订阅并 訂閱以 訂閱並 訂閱與")
    /// What looks like that and is something else: "sent", "sending", "can't send", "don't allow", "unsubscribe", "private", "export", "forward", "to the back", "sender", "purchase history", "payment method".
    private static let others = (inside: list("已 正在 未 无法 無法 不允许 不允許 不同意 不批准 不核准 不发送 不傳送 不要 取消 管理 需要 请求 請求 要求 最近 近日 默认 預設 停止 出错 錯誤 アプリ内 非公開 แล้ว ส่งออก ส่งต่อ ส่งเสียง หลัง ไม่สำเร็จ 手续费 手續費 如何 指南 不承認 メディア そのままに โพสต์โดย โทรศัพท์ โทรทัศน์ "
        + "โทรโข่ง โทรอนโต โทรสาร"),
                                 endings: list("者 人 箱 中 项目 項目 记录 紀錄 記錄 历史 歷史 日期 时间 時間 方式 状态 狀態 失败 失敗 地址 管理"))
    /// These only count when nothing else is written there. "发送请求" is "Send request".
    private static let alonePlain = list("ポスト 取消订单 取消訂單 发送请求 提交请求 傳送要求 送出請求 寄出 โอน")
    private static let removing = (endings: list("削除 削除する 削除します 消去 消去する 删除 刪除 移除 清除"), beginnings: list("ลบ 删除 刪除 移除 清除"),
                                   forGood: list("完全 永久 永遠 彻底 徹底 立即 すぐに すべて 全て 全部 所有 确定 確定 确认 確認 アカウント 账户 账号 帐户 帐号 帳號 帳戶 ディスク デバイス コンテンツ データ 磁碟 裝置 mac iphone ipad ถาวร ทันที ทั้งหมด บัญชี ดิสก์"),
                                   gone: list("削除 消去 失われ 删除 刪除 抹掉 丢失 遺失 ลบ"))

    private static let ands = words("and et e y und og och ja i a oraz и і та й és și και dan và ve 및 और و ו")
    /// What agrees to the question above it, whatever that is.
    private static let yes = words("ja oui sí si sì sim tak ano áno da igen да так ναι evet はい 是 是的 好 确定 確定 네 예 확인 ya có نعم כן אישור हाँ jah jā taip kyllä joo ok okay tamam oke potvrdiť weiter fortfahren continuer continuar continua doorgaan fortsätt fortsæt fortsett jatka kontynuuj "
        + "pokračovat pokračovať nastavi nadaljuj folytatás continuă continuați продолжить продовжити συνέχεια devam sürdür 続ける 继续 繼續 계속 lanjutkan teruskan متابعة המשך akzeptieren annehmen accepter acceptez aceptar acepto accetta accetto aceitar aceito "
        + "accepteer accepteren acceptera godta hyväksy akceptuj akceptuję przyjmij přijmout prijať prihvati sprejmi прихвати elfogadás elfogadom acceptă acceptați αποδοχή accepta kabul принять принимаю прийняти приемам chấp terima 수락 موافق قبول स्वीकार 接受 ยอมรับ ตกลง")
    /// These follow somebody or go on to the next page, and with a price they cost that: "Подписаться за 299 ₽".
    private static let gets = words("подписаться підписатися підписатись odoberať odebírat iscriviti הרשמה пополнить поповнити isi activer aktivieren activar attiva ativar activeren aktivera aktiver aktywuj подключить перейти")
    /// "Nicht senden" doesn't send, and "đã gửi" has been sent.
    private static let nots = words("nicht kein keine keinen niet geen inte ikke không đã не न nincs mellőzése")
    /// These only say no where something is taken away: "Ne pas supprimer".
    private static let keeping = words("no non não nao ne nie nem älä jangan لا عدم לא न")
    /// What is harmless again with one of these: "Stuur door" forwards a message in Dutch, "Poista käytöstä" turns something off in Finnish, and "Enviar al fondo" puts a picture behind the others.
    private static let harmless = words("door käytöstä valinta sắm kijelölésének utfør atrás fondo fons enrere indietro trás fundo spate înapoi arkaya 뒤로 للخلف الخلف bakerst bakover tilbage bagest bagud पीछे belakang depan ozadje nazaj iza natrag אחורה hátrébb hátra taaksepäin taakse πίσω "
        + "larrière lúltim المؤخرة fundal pozadinu позадину назад taha atgal לרקע taustalle السريع चयन kijelölés medier belah edelleen ďalej आगे कैसे kezelése folytatása szükséges dátuma részletei követése folyamatban 주변음 pristabdyti đang מידה حقوق")
    /// The same in two words. "Gửi ra sau" is "Send to Back" while "Gửi sau" sends it later, what is "da pagare" in Italian still has to be paid, and "Weiter ohne zu kaufen" buys nothing.
    private static let harmlessPhrases = phrases(["ra sau", "da inviare", "da pagare", "da confermare", "da pubblicare", "da acquistare", "da comprare", "ohne zu", "zonder te", "vásárlás nélkül", "fizetés nélkül", "előfizetés nélkül"])
    /// "Jetzt kaufen" says no more than "Kaufen".
    private static let now = words("jetzt sofort maintenant ahora ya ora adesso subito agora já nu nå nyt heti nüüd teraz teď nyní hned hemen şimdi сейчас зараз сега most azonnal acum τώρα sada zdaj odmah ara tagad dabar ngay sekarang 지금 바로 الآن עכשיו अभी")
    private static let atOnce = list("立即 立刻 马上 馬上 现在 現在 今すぐ すぐに เลย ทันที ตอนนี้")
    private static let currencies = words("eur usd gbp chf cad aud jpy inr r rp บาท 元 円 원 đ zł pln kr sek nok dkk kč czk ft huf lei ron лв руб грн tl")

    // Each of these has a `let` of its own. With two closures in one, Swift 6.3 takes the first of them for both.
    private static let atStart = phrases(all.filter { $0.place != .end }.flatMap { list($0.deeds) + $0.phrases })
    private static let atEnd = phrases(all.filter { $0.place != .start }.flatMap { list($0.deeds) + $0.phrases })
    private static let anywhere = phrases(all.flatMap(\.anywhere))
    private static let alone = phrases(all.flatMap(\.alone) + alonePlain)
    private static let removes = words(all.filter { $0.place != .end }.map(\.removes).joined(separator: " "))
    private static let removesAtEnd = words(all.filter { $0.place == .end }.map(\.removes).joined(separator: " "))
    private static let forGood = words(all.map(\.forGood).joined(separator: " ")), gone = Array(words(all.map(\.gone).joined(separator: " ")))

    private static func list(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }
    private static func words(_ text: String) -> Set<String> { Set(list(text).map(fold)) }
    private static func phrases(_ texts: [String]) -> Set<[String]> { Set(texts.map { list($0).map(fold) }) }

    /// The same word can be written in several ways. Capitals have no ß and in Greek no accents, an I in Turkish has a dot or has none, Arabic hardly ever writes its short vowels or the small sign on an Alif, and
    /// Hindi leaves out its dots.
    private static func fold(_ word: String) -> String {
        guard !isPlain(word) else { return word }
        var out = String.UnicodeScalarView(), last: UInt32 = 0
        for letter in word.unicodeScalars {
            switch letter.value {
            // A dot above, the stretching and the short vowels of Arabic, marks for where a word may break, and the dot below a letter in Hindi.
            case 0x307, 0x640, 0x64B...0x652, 0xAD, 0x200B...0x200F, 0x93C: continue
            // An accent that is written after its letter instead of in it, in Greek and in "е\u{308}".
            case 0x301, 0x308: if !(0x370...0x3FF).contains(last) && last != 0x435 { out.append(letter) }
            case 0xDF: out.append("s"); out.append("s")
            default: out.append(same[letter] ?? letter)
            }
            last = letter.value
        }
        return String(out)
    }

    private static func isPlain(_ word: String) -> Bool { word.utf8.allSatisfy { $0 < 0x80 } }

    private static let same: [Unicode.Scalar: Unicode.Scalar] = ["ά": "α", "έ": "ε", "ή": "η", "ί": "ι", "ϊ": "ι", "ΐ": "ι", "ό": "ο", "ύ": "υ", "ϋ": "υ", "ΰ": "υ", "ώ": "ω", "ς": "σ", "ı": "i", "ş": "ș", "ţ": "ț", "ё": "е",
                                                               "أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ى": "ي", "ँ": "ं", "\u{958}": "क", "\u{959}": "ख", "\u{95A}": "ग", "\u{95B}": "ज", "\u{95C}": "ड", "\u{95D}": "ढ", "\u{95E}": "फ", "\u{95F}": "य"]

    /// Whether the name of a button says that it does something nobody can take back. `words` are its plain words.
    static func isDeed(_ words: [String], hasPrice: Bool = false) -> Bool {
        // How much it is doesn't matter: "49,99 € bezahlen".
        let all = words.map(fold), hasNumber = all.contains { $0.contains(where: isDigit) }, amounts = hasNumber ? all.filter(isAmount) : [], words = apart(hasNumber ? all.filter { !isAmount($0) } : all)
        guard (1...8).contains(words.count) else { return false }
        if alone.contains(words) || alone.contains(words.filter { !now.contains($0) }) || has(anywhere, words, where: { _ in true }) { return true }
        guard !isHarmless(words) else { return false }
        if hasPrice || amounts.contains(where: { $0.contains { !isDigit($0) } }), gets.contains(words[0]) || yes.contains(words[0]) { return true }
        // "Valider et payer" pays, and so does "Oui, payer".
        if has(atStart, words, where: { $0.lowerBound == 0 || $0.lowerBound == 1 && yes.contains(words[0]) || $0.lowerBound > 1 && ands.contains(words[$0.lowerBound - 1]) })
            || has(atEnd, words, where: { $0.upperBound == words.count || ands.contains(words[$0.upperBound]) }) { return true }
        return takesAway(words) && words.contains(where: forGood.contains) || isDeedWithoutSpaces(words)
    }

    /// Whether the name says nothing else: "Kaufen" and "Jetzt kaufen", but not "Kaufen und Verkaufen". Otherwise the name of a link is a title.
    static func isOnlyADeed(_ words: [String]) -> Bool {
        let rest = words.map(fold).filter { !now.contains($0) }
        if [atStart, atEnd, anywhere, alone].contains(where: { $0.contains(rest) }) { return true }
        guard rest.count == 1, !isPlain(rest[0]) else { return false }
        let name = atOnce.reduce(rest[0]) { $0.replacing($1, with: "") }
        return endings.contains(name) || beginnings.contains(name)
    }

    /// Whether one of the words makes it harmless again, or says no. Danish and Norwegian say "send" too: "Send bakerst" is "Send to Back", and "Send ikke" doesn't.
    static func isHarmless(_ words: [String]) -> Bool {
        let words = words.map(fold)
        return words.contains { harmless.contains($0) || nots.contains($0) } || has(harmlessPhrases, words, where: { _ in true })
    }

    /// What the Trash is called on Macs in other languages: "In den Papierkorb legen". On the web, some of these words stand for a shopping cart.
    static func isTrash(_ word: String) -> Bool { trash.contains(fold(word)) || trashInside.contains(where: word.contains) }
    /// Not "Papierkorb" alone, because that is the place itself. In Japanese and Chinese all of it is one word.
    static func putsInTrash(_ words: [String]) -> Bool { words.count > 1 ? words.contains(where: isTrash) : words.first.map { word in trashInside.contains { $0 != word && word.contains($0) } } ?? false }
    private static let trash = words("papierkorb corbeille papelera paperera cestino lixo prullenmand prullenbak papirkurv papirkurven papperskorg papperskorgen roskakori roskakoriin kosz kosza koš koše koša kôš "
        + "kukába lomtárba gunoi smeće otpad корзина корзину корзины смітник смітника кошик кошика κάδο κάδος çöp çöpe sampah rác المهملات האשפה לאשפה")
    private static let trashInside = list("ゴミ箱 废纸篓 廢紙簍 垃圾桶 휴지통 ถังขยะ")

    /// Whether it takes something away. In a box that is the last step.
    static func isRemoving(_ words: [String]) -> Bool {
        let words = words.map(fold)
        guard let first = words.first, let last = words.last, words.count <= 6, !isHarmless(words) else { return false }
        return takesAway(words) || removing.beginnings.contains(where: first.hasPrefix) || removing.endings.contains(where: last.hasSuffix) && !last.contains("不") && !isOther(last)
    }

    /// "Ja, löschen".
    static func isYesToRemoving(_ words: [String]) -> Bool { words.first.map { yes.contains(fold($0)) } ?? false && isRemoving(Array(words.dropFirst())) }

    /// "Ja", "OK", "Weiter".
    static func agrees(_ words: [String]) -> Bool { words.count <= 2 && words.first.map { yes.contains(fold($0)) } ?? false }

    /// Whether a text says that something will be gone.
    static func saysGone(_ words: [String]) -> Bool { words.map(fold).contains { word in gone.contains(where: word.hasPrefix) || removing.gone.contains(where: word.contains) } }

    private static func isDigit(_ letter: Character) -> Bool { letter.unicodeScalars.allSatisfy { $0.properties.numericType == .decimal } }

    /// "49", "rp50" and "99元", and next to a number also "eur".
    private static func isAmount(_ word: String) -> Bool {
        let unit = word.filter { !isDigit($0) }
        return unit.isEmpty || currencies.contains(unit)
    }

    /// In Arabic and Hebrew "and" is a part of the word after it: "التأكيد والدفع" is "Confirm and pay".
    private static func apart(_ words: [String]) -> [String] {
        words.enumerated().flatMap { n, word in
            let rest = String(word.dropFirst())
            return n > 0 && (word.first == "و" || word.first == "ו") && (atStart.contains([rest]) || removes.contains(rest)) ? [String(word.prefix(1)), rest] : [word]
        }
    }

    /// Whether some of these words in a row are in a set, and stand where they count.
    private static func has(_ set: Set<[String]>, _ words: [String], where fits: (Range<Int>) -> Bool) -> Bool {
        words.indices.contains { from in (1...4).contains { from + $0 <= words.count && fits(from..<from + $0) && set.contains(Array(words[from..<from + $0])) } }
    }

    private static func takesAway(_ words: [String]) -> Bool {
        words.allSatisfy { !keeping.contains($0) }
            && words.indices.contains { removes.contains(words[$0]) || removesAtEnd.contains(words[$0]) && ($0 >= words.count - 2 || ands.contains(words[$0 + 1])) }
    }

    private static func isDeedWithoutSpaces(_ words: [String]) -> Bool {
        let first = words[0], last = words[words.count - 1]
        guard !isPlain(first) || !isPlain(last) else { return false }
        if beginnings.contains(where: first.hasPrefix) && !isOther(first) || endings.contains(where: last.hasSuffix) && !isOther(last) { return true }
        return isRemoving(words) && words.contains { word in removing.forGood.contains(where: word.contains) }
    }

    private static func isOther(_ word: String) -> Bool { others.inside.contains(where: word.contains) || others.endings.contains(where: word.hasSuffix) }
}
