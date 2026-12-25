<div align="center">

<img src="docs/imagens/icone.png" width="148" alt="Ícone do Disk Lens">

# Disk Lens

**Entenda, limpe e organize o disco do seu Mac.**<br>
Rápido, bonito e local. Nada muda sem a sua aprovação.

[![Versão](https://img.shields.io/badge/vers%C3%A3o-0.2.1%20beta-0A66F0)](https://github.com/Gril0/disk-lens/releases)
[![macOS](https://img.shields.io/badge/macOS-14%20ou%20mais%20novo-14151A)](#requisitos)
[![Chips](https://img.shields.io/badge/Apple%20Silicon%20e%20Intel-14151A)](#requisitos)
[![Testes](https://github.com/Gril0/disk-lens/actions/workflows/testes.yml/badge.svg?branch=main)](https://github.com/Gril0/disk-lens/actions/workflows/testes.yml)
[![Licença](https://img.shields.io/badge/licen%C3%A7a-MIT-00A67E)](LICENSE)

### [Baixar o Disk Lens](https://github.com/Gril0/disk-lens/releases)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/imagens/visao-geral-escuro.png">
  <img src="docs/imagens/visao-geral.png" alt="Visão geral do Disk Lens: espaço usado, o que mais pesa e recomendações">
</picture>

</div>

## O que ele faz

- **Mostra para onde foi o espaço.** Analisa o disco inteiro em segundos, só lendo, e diz quem criou cada pasta.
- **Ajuda a limpar.** Encontra sobras de projetos, instaladores, caches, arquivos grandes parados e cópias iguais.
- **Organiza por assunto.** Separa arquivos soltos em pastas e cria tags do Finder com os nomes que você usa.
- **Repete sozinho, se você quiser.** Aprove uma regra para Downloads, por exemplo, e ele cuida só dos arquivos novos.
- **Conversa com a sua IA.** Funciona com o ChatGPT e com o Claude. Eles sugerem, você decide.
- **Desfaz.** Toda mudança fica no Histórico, com o botão Reverter.

## Você decide item por item

Nada vem marcado. Escolha o que muda, troque a pasta de destino e confira a lista antes de aprovar. Remover é sempre mandar para a Lixeira.

<img src="docs/imagens/revisar.png" alt="Tela Revisar: escolher arquivos e trocar o destino de cada um">

## Tudo de um assunto em um lugar só

As tags são as do próprio Finder. Veja o que é da faculdade, do trabalho ou da viagem, mesmo com os arquivos em pastas diferentes.

<img src="docs/imagens/tags.png" alt="Tela Tags: arquivos de um assunto, em lugares diferentes">

## Encontre qualquer coisa

Navegue pelos lugares do Mac, busque pelo nome e ordene por tamanho, quantidade de arquivos ou mudança mais recente.

<img src="docs/imagens/explorar.png" alt="Tela Explorar: pastas de Documentos por tamanho">

<sub>As telas usam dados de exemplo.</sub>

## Instalar

1. Baixe o arquivo **.dmg** em [Releases](https://github.com/Gril0/disk-lens/releases) e arraste o Disk Lens para **Aplicativos**.
2. Abra o app. O macOS avisa que não conseguiu verificá-lo.
3. Em **Ajustes do Sistema › Privacidade e Segurança**, clique em **Abrir Mesmo Assim**. Isso só acontece na primeira vez.
4. Siga as boas-vindas. O Acesso Total ao Disco é opcional: sem ele, algumas pastas ficam fora da análise.

O aviso aparece porque a beta ainda não tem a verificação paga da Apple. Se preferir, [compile você mesmo](#compilar).

### Requisitos

- macOS 14 (Sonoma) ou mais novo
- Mac com Apple Silicon ou Intel. O instalador é o mesmo

O app é feito e testado em um MacBook com Apple Silicon e macOS 26. O suporte a Intel e ao macOS 14 e 15 é novo: se algo não funcionar, [conte aqui](https://github.com/Gril0/disk-lens/issues).

### Atualizar

O Disk Lens procura versões novas uma vez por dia e avisa. Nada é instalado sem o seu clique, e ele só aceita uma versão assinada por quem fez a que você já tem. Para procurar na hora: menu **Disk Lens › Procurar Atualizações**.

Quem está na 0.2.0 precisa baixar a 0.2.1 uma vez, porque a atualização começou nela.

## Usar com IA

Todas as conexões começam desligadas e ficam em **Conexões**.

| Onde | Como ligar |
|---|---|
| **ChatGPT**, dentro do Disk Lens | Entre com a sua conta. Usa o seu plano, sem chave |
| **Claude**, na aba Chat do app | Conexões › Claude › Como instalar › **Adicionar ao Claude** |
| **Claude Code** | Rode os dois comandos abaixo e ligue o Claude em Conexões |
| **Outro computador seu** | MCP pela rede, para um endereço que você escolher, com token |

```bash
claude plugin marketplace add Gril0/disk-lens
claude plugin install disk-lens@disk-lens
```

A IA só lê e propõe. Ela não consegue aprovar, apagar nem ligar regras.

## Privacidade e segurança

- **A análise fica no Mac.** O app não tem servidor próprio nem coleta dados de uso. Uma vez por dia ele consulta esta página do GitHub para ver se há versão nova; dá para desligar.
- **Você escolhe o que a IA vê:** nomes, tamanhos e lugares. O conteúdo dos arquivos nunca é enviado.
- **Pastas de apps, projetos e do sistema são protegidas.** Mover nunca sobrescreve outro arquivo.
- **Antes de mexer, o app confere** se cada arquivo ainda é o mesmo.

Achou uma falha de segurança? [Avise em particular](https://github.com/Gril0/disk-lens/security/advisories/new) e veja a [política de segurança](SECURITY.md).

## Esta é uma beta

Comece com poucos itens e só esvazie a Lixeira depois de conferir. Encontrou um problema ou tem uma ideia? [Conte aqui](https://github.com/Gril0/disk-lens/issues).

## Compilar

Só com as Command Line Tools da Apple, sem o Xcode.

```bash
./build.sh            # compila, monta "build/Disk Lens.app" e abre
./build.sh --install  # instala em ~/Applications
./build.sh --dmg      # gera o instalador, para Apple Silicon e Intel
./test.sh             # testes
./check.sh            # verificações do app, em pastas de mentira
```

Para o macOS não esquecer o Acesso Total ao Disco a cada compilação, rode `./make-cert.sh` uma vez.

Para saber mais: [Escopo](docs/ESCOPO.md) e [Arquitetura](docs/ARQUITETURA.md).

## Licença

[MIT](LICENSE)
