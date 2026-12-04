FROM docker.io/library/ubuntu:26.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update -qqy \
    && apt-get -qqy install mmdebstrap e2fsprogs libarchive13t64 dosfstools fdisk mtools \
    && apt-get clean

CMD ["mmdebstrap"]
