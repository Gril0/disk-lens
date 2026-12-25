# Disk Lens

App nativo e local para macOS que analisa o disco, ajuda a limpar e organiza pastas. Você faz tudo à mão ou com a ajuda de uma IA conectada por MCP. Nada muda no disco sem a sua aprovação.

> **Versão beta (0.1.0).** O app já analisa o disco, move arquivos soltos e manda para a Lixeira depois da sua aprovação, com Reverter.

## O que a beta já faz

- Analisa o disco inteiro em segundos, só lendo.
- Mostra o que mais pesa, quem criou cada pasta e o que não pôde ser lido.
- Sugere limpeza: sobras de projetos, instaladores, compactados grandes e caches.
- Separa arquivos soltos por tipo e assunto, em pastas novas.
- Cria tags do Finder por assunto, com sugestões que aprendem os nomes que você prefere, e mostra tudo de um assunto em um lugar só.
- Repete a organização sozinho nos lugares que você aprovar, só com arquivos novos.
- Busca pastas e arquivos pelo nome e mostra os maiores e os parados há mais de 6 meses.
- Aprova item por item, guarda no histórico e reverte.
- Conversa com o ChatGPT, com a sua conta e o seu plano, e recebe propostas para revisar.
- Fica na barra de menus; o Dock só aparece com a janela aberta.

- Acha cópias iguais e sugere tags pelo texto dos arquivos, só nas pastas que você escolher e sem nada sair do Mac.
- Recebe propostas do ChatGPT depois da análise, do Claude pelo plugin e de outro computador seu pela rede. Tudo vem desligado, e nada é aprovado sem você.

## Usar com o Claude

**App do Claude, aba Chat:** no Disk Lens, abra Conexões › Claude › Como instalar e clique em Adicionar ao Claude.

**Claude Code, no Terminal ou na aba Code:** rode uma vez e depois ligue a chave do Claude em Conexões:

```
claude plugin marketplace add Gril0/disk-lens
claude plugin install disk-lens@disk-lens
```

### Instalar a beta

Precisa de Mac com Apple Silicon e macOS 26. A beta não tem a assinatura paga da Apple, então o macOS bloqueia a primeira abertura:

1. Coloque o **Disk Lens** em Aplicativos e tente abrir.
2. Em Ajustes › Privacidade e Segurança, clique em **Abrir Mesmo Assim**.
3. No app, siga as boas-vindas para liberar o Acesso Total ao Disco.

É uma beta: comece com poucos itens e só esvazie a Lixeira depois de conferir.

## O que ele vai fazer

- **Analisar em níveis:** primeiro diz o tamanho do trabalho, depois aprofunda só onde vale a pena.
- **Limpar:** mostra o que ocupa espaço e o que dá para remover, sempre pela Lixeira.
- **Organizar:** propõe uma arrumação para pastas bagunçadas e tags do Finder conforme o contexto.
- **Trabalhar com IA:** ChatGPT dentro do app, com a sua conta; Claude (por plugin) e ai-center por MCP. Todos só analisam e propõem.

## Princípios

1. **Local.** O índice do disco fica no Mac. Uma IA só recebe dados se você a conectar.
2. **A decisão é sua.** A IA propõe; só a pessoa aprova, dentro do app.
3. **Dá para desfazer.** Remover é mandar para a Lixeira, e toda mudança fica no histórico.
4. **Rápido.** O resultado aparece enquanto a análise roda.

## Rodar

```bash
./build.sh            # compila, monta "build/Disk Lens.app" e abre
./make-cert.sh        # uma vez: certificado local, para o macOS não esquecer o Acesso Total ao Disco
./build.sh --install  # instala em ~/Applications, necessário para abrir junto com o Mac
./build.sh --zip      # gera o arquivo da versão, em build/
./test.sh             # testes, sem precisar do Xcode
```

## Requisitos

- Mac com Apple Silicon (o foco é o MacBook M5)
- macOS 26 ou mais novo
- Command Line Tools da Apple para compilar, sem precisar do Xcode

## Documentos

- [Escopo](docs/ESCOPO.md): o que entra, níveis de análise e regras de segurança
- [Arquitetura](docs/ARQUITETURA.md): proposta técnica e pontos em aberto

## Licença

[MIT](LICENSE)
