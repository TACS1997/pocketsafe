# PocketSafe's own texts (not in Cashew's translation sheet). Writes them into the generated en / pt / pt-PT files.
# Portuguese is always Portugal Portuguese. Run from the repo root: python3 tools/pocketsafe_strings.py
import json, os

S = {
 "ps-catch-title": ("Purchase catching", "Apanhar compras"),
 "ps-catch-sub": ("Adds what you pay with the phone or card, after you confirm", "Adiciona o que paga com o telemóvel ou cartão, depois de confirmar"),
 "ps-catch-explain": ("When you pay with Google Wallet, MB WAY, Revolut or your card, the payment notification is read on the phone and PocketSafe asks \"Add it?\". Nothing is added until you tap Add or Edit, and nothing leaves the phone.",
                      "Quando paga com o Google Wallet, MB WAY, Revolut ou o cartão, a notificação do pagamento é lida no telemóvel e o PocketSafe pergunta \"Adicionar?\". Nada é adicionado sem tocar em Adicionar ou Editar, e nada sai do telemóvel."),
 "ps-catch-on": ("On: payments will be caught", "Ligado: os pagamentos vão ser apanhados"),
 "ps-catch-enable": ("Allow notification access", "Permitir acesso às notificações"),
 "ps-catch-restricted": ("If PocketSafe's switch is greyed out (apps installed from a file, Android 13+): open App info → ⋮ (top right) → Allow restricted settings, then try again.",
                         "Se o interruptor do PocketSafe estiver cinzento (apps instaladas por ficheiro, Android 13+): abra Informações da app → ⋮ (canto superior) → Permitir definições restritas e tente outra vez."),
 "ps-app-info": ("Open App info", "Abrir Informações da app"),
 "ps-caught-waiting": ("Waiting for you", "À sua espera"),
 "ps-ignore": ("Ignore", "Ignorar"),
 "ps-catch-apps": ("Apps read", "Apps lidas"),
 "ps-catch-apps-none": ("Your bank's app appears here after its first notification with a € amount; turn it on to read it.",
                        "A app do seu banco aparece aqui depois da primeira notificação com um valor em €; ligue-a para ser lida."),
 "ps-catch-seen": ("Showed an amount in a notification", "Mostrou um valor numa notificação"),
 "ps-catch-unknown": ("{count} not understood", "{count} não percebidas"),
 "ps-catch-unknown-sub": ("From apps that are read, with an amount, but not recognised as a payment.", "De apps lidas, com valor, mas não reconhecidas como pagamento."),
 "ps-report": ("Report to the developer", "Enviar ao programador"),
 "ps-report-sub": ("Sends these texts so PocketSafe learns to read them", "Envia estes textos para o PocketSafe aprender a lê-los"),
 "ps-report-privacy": ("The notification texts above are sent privately to the developer as a bug report.", "Os textos das notificações acima são enviados em privado ao programador como relatório de erro."),
 "ps-report-hint": ("Anything to add? (optional)", "Algo a acrescentar? (opcional)"),
 "ps-send": ("Send", "Enviar"),
 "ps-sent": ("Sent, thank you!", "Enviado, obrigado!"),
 "ps-send-failed": ("Couldn't send. Check the internet and try again.", "Não foi possível enviar. Verifique a internet e tente outra vez."),
 "ps-feedback-not-ready": ("Feedback isn't set up in this version yet.", "As sugestões ainda não estão configuradas nesta versão."),
 "ps-update-available": ("PocketSafe {version} is ready", "PocketSafe {version} está pronto"),
 "ps-update-tap": ("Tap to see what's new and update", "Toque para ver as novidades e atualizar"),
 "ps-whats-new": ("What's new in {version}", "Novidades da {version}"),
 "ps-update": ("Update", "Atualizar"),
 "ps-later": ("Later", "Depois"),
 "ps-downloading": ("Downloading the update…", "A transferir a atualização…"),
 "ps-update-failed": ("The update couldn't be downloaded or installed. If asked, allow installs from PocketSafe and try again.",
                      "Não foi possível transferir ou instalar a atualização. Se pedir, permita instalações a partir do PocketSafe e tente outra vez."),
 "ps-up-to-date": ("You have the latest version", "Tem a versão mais recente"),
 "ps-check-updates": ("Check for updates", "Procurar atualizações"),
 "ps-bottom-bar": ("Bottom bar button", "Botão da barra inferior"),
 "ps-bottom-bar-desc": ("Page shown instead of Budgets (you can also long-press a bottom-bar button)",
                        "Página mostrada em vez de Orçamentos (também pode manter premido um botão da barra inferior)"),
 "ps-cat-health": ("Health", "Saúde"),
 "ps-cat-pets": ("Pets", "Animais"),
 "ps-the-rest": ("The rest", "O resto"),
 "ps-bill-splitter-home": ("Bill splitter button on Home", "Botão de partilha de despesas no Início"),
 "ps-loan-account": ("Change an account's balance", "Alterar o saldo de uma conta"),
 "ps-loan-account-desc": ("Off: the loan is only tracked here and no account changes",
                          "Desligado: o empréstimo só fica registado aqui e nenhuma conta muda"),
 "ps-loan-still-have": ("How much of it I still have", "Quanto ainda tenho dele"),
 "ps-loan-offset": ("Loan not in the account: {loan}", "Empréstimo fora da conta: {loan}"),
 # Cashew's pt-PT text was wrong for these
 "correct-total-balance": ("Correct Total Balance", "Corrigir saldo total"),
 "default-category-account-amount-balancing": ("Balance Correction", "Correção de saldo"),
 "update-total-balance": ("Update Total Balance", "Atualizar o saldo total"),
 "updated-total-balance": ("Updated Total Balance", "Saldo total atualizado"),
 "transfer-balance": ("Transfer Balance", "Transferir saldo"),
 "transferred-balance": ("Transferred Balance", "Saldo transferido"),
 "update-both-transfers-question": ("Update Both Balance Transfers?", "Atualizar as duas partes da transferência?"),
 "delete-both-transfers-question": ("Delete Both Balance Transfers?", "Eliminar as duas partes da transferência?"),
 "correct-balance": ("Correct Balance", "Corrigir saldo"),
 "ps-based-on-cashew": ("Based on Cashew by James Kokoska (GPL-3.0)", "Baseado no Cashew de James Kokoska (GPL-3.0)"),
}

d = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "budget", "assets", "translations", "generated")
for name, i in (("en.json", 0), ("pt-PT.json", 1), ("pt.json", 1)):
    p = os.path.join(d, name)
    data = json.load(open(p, encoding="utf-8"))
    for k, v in S.items():
        data[k] = v[i]
    json.dump(data, open(p, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print("ok", len(S))
