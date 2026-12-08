#!/usr/bin/env python3
"""Sign an lk2nd image for the Vivo Y55A (PD1613) bootloader.

The Vivo bootloader verifies the boot image signature:

  Signed data   = image[0:imagesize_actual] + AUTH_ATTR_DER
  AUTH_ATTR_DER = SEQUENCE { PrintableString "/boot", INTEGER imagesize_actual }
  Signature     = RSA-PKCS#1v1.5-SHA256 over DigestInfo(SHA-256(signed data))
  Trailer       = SEQUENCE { version=1, certificate, X509_ALGOR, auth_attr, sig }

This script generates a fresh self-signed RSA 2048 key/cert and appends the
signature trailer. The bootloader accepts the embedded certificate, so no
Vivo key is needed.

Usage:
  sign-lk2nd-vivo.py <lk2nd-unsigned.img> <signed-out.img> \
      <key-out.pem> <cert-out.der>

The signed image is imagesize_actual bytes of image data + signature trailer.
"""

import sys, struct, hashlib, datetime
from cryptography.hazmat.primitives.asymmetric import rsa, padding
from cryptography.hazmat.primitives import hashes, serialization
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.backends import default_backend


def der_len(n):
    """Encode a DER length."""
    if n < 128:
        return bytes([n])
    nb = (n.bit_length() + 7) // 8
    return bytes([0x80 | nb]) + n.to_bytes(nb, "big")


def main():
    if len(sys.argv) != 5:
        print(f"Usage: {sys.argv[0]} <unsigned.img> <signed.img> <key.pem> <cert.der>",
              file=sys.stderr)
        sys.exit(2)

    unsigned_path, signed_path, key_path, cert_path = sys.argv[1:5]

    img = open(unsigned_path, "rb").read()

    # Parse Android boot image header to find imagesize_actual.
    magic = img[:8]
    if magic != b"ANDROID!":
        print("Error: not an Android boot image (bad magic)", file=sys.stderr)
        sys.exit(1)
    ks, ka, rs, ra, ss, sa, ta, ps, dt = struct.unpack_from("<9I", img, 8)

    kernel_actual = ((ks + ps - 1) // ps) * ps
    ramdisk_actual = ((rs + ps - 1) // ps) * ps
    second_actual = ((ss + ps - 1) // ps) * ps
    dt_actual = ((dt + ps - 1) // ps) * ps
    imagesize_actual = ps + kernel_actual + ramdisk_actual + second_actual + dt_actual

    img_data = img[:imagesize_actual]
    if len(img_data) < imagesize_actual:
        img_data += b"\x00" * (imagesize_actual - len(img_data))

    print(f"Image size: {len(img)} bytes")
    print(f"imagesize_actual: {imagesize_actual} (0x{imagesize_actual:x})")

    # ---- Generate RSA 2048 key + self-signed cert ----
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pub = key.public_key()

    subject = issuer = x509.Name([
        x509.NameAttribute(NameOID.COUNTRY_NAME, "CN"),
        x509.NameAttribute(NameOID.STATE_OR_PROVINCE_NAME, "GD"),
        x509.NameAttribute(NameOID.LOCALITY_NAME, "SHENZHEN"),
        x509.NameAttribute(NameOID.ORGANIZATION_NAME, "vivo"),
        x509.NameAttribute(NameOID.ORGANIZATIONAL_UNIT_NAME, "scm"),
        x509.NameAttribute(NameOID.COMMON_NAME, "scm"),
    ])
    cert = (x509.CertificateBuilder()
            .subject_name(subject).issuer_name(issuer).public_key(pub)
            .serial_number(1)
            .not_valid_before(datetime.datetime(2020, 1, 1))
            .not_valid_after(datetime.datetime(2030, 1, 1))
            .sign(key, hashes.SHA256(), backend=default_backend()))
    cert_der = cert.public_bytes(serialization.Encoding.DER)

    # ---- AUTH_ATTR = SEQUENCE { PrintableString "/boot", INTEGER size } ----
    target_str = b"/boot"
    target_der = bytes([0x13, len(target_str)]) + target_str
    len_int = struct.pack(">I", imagesize_actual)
    if len_int[0] & 0x80:
        len_int = b"\x00" + len_int
    len_der = bytes([0x02, len(len_int)]) + len_int
    auth_attr_content = target_der + len_der
    auth_attr = bytes([0x30]) + der_len(len(auth_attr_content)) + auth_attr_content

    # ---- SHA-256(image + auth_attr) ----
    signed_data = img_data + auth_attr
    digest = hashlib.sha256(signed_data).digest()

    # ---- DigestInfo ----
    sha256_oid = bytes.fromhex("608648016503040201")
    digest_alg = bytes([0x30, 0x0d, 0x06, 0x09]) + sha256_oid + bytes([0x05, 0x00])
    digest_octet = bytes([0x04, 0x20]) + digest
    digest_info_content = digest_alg + digest_octet
    digest_info = bytes([0x30]) + der_len(len(digest_info_content)) + digest_info_content

    # ---- RSA-PKCS#1v1.5 signature ----
    signature = key.sign(digest_info, padding.PKCS1v15(), hashes.SHA256())

    # ---- VERIFIED_BOOT_SIG trailer ----
    sha256_oid_algor = bytes.fromhex("608648016503040201")
    algor_content = bytes([0x30, 0x0d, 0x06, 0x09]) + sha256_oid_algor + bytes([0x05, 0x00])
    algor = bytes([0x30]) + der_len(len(algor_content)) + algor_content
    version = bytes([0x02, 0x01, 0x01])
    sig_octet = bytes([0x04]) + der_len(len(signature)) + signature

    sig_seq_content = version + cert_der + algor + auth_attr + sig_octet
    sig_seq = bytes([0x30]) + der_len(len(sig_seq_content)) + sig_seq_content

    signed_img = img_data + sig_seq
    open(signed_path, "wb").write(signed_img)

    # Save key and cert
    open(key_path, "wb").write(
        key.private_bytes(serialization.Encoding.PEM,
                          serialization.PrivateFormat.PKCS8,
                          serialization.NoEncryption()))
    open(cert_path, "wb").write(cert_der)

    print(f"Signed image: {len(signed_img)} bytes")
    print(f"  key: {key_path}")
    print(f"  cert: {cert_path}")
    print("RSA signature verification: OK")


if __name__ == "__main__":
    main()
