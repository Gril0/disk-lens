# Política de segurança

O Disk Lens lê o disco e mexe em arquivos com a sua aprovação. Por isso, falhas de segurança têm prioridade sobre qualquer novidade.

*Found a vulnerability? Please [report it privately](https://github.com/Gril0/disk-lens/security/advisories/new). English is welcome.*

## Versões atendidas

Só a versão mais nova, em [Releases](https://github.com/Gril0/disk-lens/releases), recebe correções. Durante a beta, a correção sai em uma versão nova, sem atualizar as anteriores.

## Como avisar

**[Envie um aviso privado](https://github.com/Gril0/disk-lens/security/advisories/new).** Só quem mantém o projeto vê. Não abra uma issue pública: ela mostra a falha para todo mundo antes da correção.

Conte, se souber:

- a versão do Disk Lens e do macOS, e se o Mac é Apple Silicon ou Intel;
- os passos para repetir o problema;
- o que alguém conseguiria fazer com ele.

Use arquivos de exemplo. Não mande nomes, caminhos, tokens ou telas com dados pessoais.

## O que acontece depois

1. A meta é confirmar o recebimento em até 7 dias.
2. Você fica sabendo se a falha foi confirmada e como vai ser corrigida.
3. A correção sai em uma versão nova, e só depois os detalhes são publicados.
4. Se quiser, o seu nome aparece no agradecimento.

Hoje não há recompensa em dinheiro.

## O que mais interessa

- Mover, apagar ou etiquetar um arquivo sem a aprovação da pessoa.
- Uma IA, o plugin ou a conexão pela rede aprovar, executar ou ligar uma regra.
- Sair do Mac algo que a pessoa não liberou em "O que a IA vê".
- Nome de arquivo ou texto que faça o app ou a IA agir como se fosse uma ordem.
- Entrar pela rede sem o token ou a partir de um endereço não autorizado.
- Instalar uma atualização que não foi assinada por quem faz o app.
- Ler ou vazar o login do ChatGPT ou o token da rede.

## O que já é conhecido

- **O macOS avisa na primeira abertura.** A beta não tem a verificação paga da Apple.
- **A conexão pela rede não é criptografada.** Ela começa desligada, e a tela pede uma rede sua ou uma VPN.
- **Quem já controla a sua conta no Mac** consegue ler o que o Disk Lens lê. O app não protege contra isso.

## Como o app se protege

- Nada muda no disco sem aprovação. Antes de cada mudança, o app confere se o arquivo ainda é o mesmo.
- Remover é mandar para a Lixeira, mover nunca sobrescreve, e tudo fica no Histórico.
- Pastas de apps, de projetos e do sistema são protegidas.
- As IAs só leem e propõem. Todas as conexões começam desligadas.
- Logins e tokens ficam nas Chaves do macOS.
- Uma atualização só é aceita se tiver a mesma assinatura do app instalado.

Os detalhes estão em [Arquitetura](docs/ARQUITETURA.md).

## Para baixar com segurança

Baixe só da página de [Releases](https://github.com/Gril0/disk-lens/releases). Cada versão traz o SHA-256 do arquivo. Para conferir:

```bash
shasum -a 256 ~/Downloads/Disk-Lens-*.dmg
```
