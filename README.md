# Welcome to the xiv-craftsmanship IaC project

A repository for IaC development using AWS CDK and TypeScript.

## Useful commands

### Start execution environment

```sh
devbox shell
```

### Show infrastructure differences

```sh
npm run cdk:{environment} diff
```

### Perform infrastructure deployment all

```sh
npm run cdk:{environment} deploy
```

### Perform infrastructure deployment stack

```sh
npm run cdk:{environment} deploy {stack name}
```

## snippet

### Service

```sh
npm run cdk:develop deploy XivCraftsmanshipStack
```

## Branch strategy

- `develop` is the default and development integration branch. Create working branches from it and target normal pull requests at `develop`.
- `main` is the release branch. Release through a `develop` → `main` pull request, rather than direct development commits.
- Merge only after applicable CI checks succeed and explicit approval is given.
- Delete merged working branches as routine maintenance.
- Infrastructure deployment is separate from development branch integration and requires explicit authorization.
