# Escopo

## Níveis de análise

| Nível | O que responde | Como |
|---|---|---|
| 0. Estimativa | Quantos itens há no disco, quanto está ocupado e quão trabalhosa será a análise | Contadores do próprio volume, sem percorrer pastas |
| 1. Mapa | Peso, número de arquivos e de subpastas de cada pasta | Percorre os metadados, sem abrir arquivos |
| 2. Detalhe | Tipos, arquivos grandes, itens antigos, caches e sobras de desenvolvimento | Regras sobre o índice do nível 1 |
| 3. Profundo | Arquivos duplicados e contexto das pastas | Lê conteúdo, só nas pastas escolhidas |

O nível 0 vale para o volume inteiro e soma arquivos e pastas. A separação por pasta aparece no nível 1.

Depois do nível 1, o app sugere onde aprofundar primeiro, em vez de aplicar os níveis 2 e 3 ao disco todo.

## Limpeza

- Lista o que pode sair, com o motivo e o espaço que volta.
- Remover é mandar para a Lixeira. O espaço só volta quando a Lixeira é esvaziada, e o app deixa isso claro.
- Pastas do sistema ficam protegidas.

## Organização

- Você pede à IA para organizar uma pasta e recebe um plano: o que criar, mover e renomear.
- Tags do Finder são sugeridas conforme o contexto de cada pasta.
- Dá para aprovar tudo, só uma parte ou editar antes.
- As mesmas mudanças podem ser feitas à mão, sem IA.

## Como uma mudança acontece

1. **Proposta:** feita por você, por uma regra do app ou pela IA.
2. **Revisão:** o app mostra cada item, com antes e depois.
3. **Aprovação:** só a pessoa, no app. O MCP não tem ferramenta para aprovar.
4. **Conferência:** antes de executar, o app verifica se os arquivos ainda são os mesmos.
5. **Execução e histórico:** cada passo é registrado e pode ser desfeito enquanto o arquivo existir.

## Permissões

- **Acesso Total ao Disco:** para ver o disco inteiro. O macOS não permite pedir com um botão; o app explica e abre os Ajustes no lugar certo.
- **Sem essa permissão:** o app funciona nas pastas que você escolher e avisa o que ficou de fora.
