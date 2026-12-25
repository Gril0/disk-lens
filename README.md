# Disk Lens

App nativo e local para macOS que analisa o disco, ajuda a limpar e organiza pastas. Você faz tudo à mão ou com a ajuda de uma IA conectada por MCP. Nada muda no disco sem a sua aprovação.

> **Situação:** o app já analisa o disco de verdade, só lendo. Move arquivos soltos e manda para a Lixeira depois da sua aprovação, com Reverter. Ainda não cria tags.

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
