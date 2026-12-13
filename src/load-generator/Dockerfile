FROM public.ecr.aws/amazonlinux/amazonlinux:2023-minimal

RUN microdnf --releasever=latest upgrade -y \
    && \
    microdnf clean all

COPY helpers.js /artillery/helpers.js
COPY scenario.yml /artillery/scenario.yml
