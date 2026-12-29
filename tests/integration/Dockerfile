FROM ubuntu:24.04

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      build-essential ca-certificates cpanminus curl nginx perl && \
    cpanm --notest --mirror https://cpan.metacpan.org --mirror-only Test::Nginx@0.32 && \
    rm -rf /var/lib/apt/lists/* /root/.cpanm

WORKDIR /work
RUN mkdir -p t

ENV PERL5LIB=/helpers
CMD ["prove", "-rv", "/tests"]
