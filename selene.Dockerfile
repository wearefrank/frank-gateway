FROM rust:1.100

RUN cargo install selene

CMD ["selene", "src"]
