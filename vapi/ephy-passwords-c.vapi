// What lib/passwords needs from C: nettle, and libsecret's schema struct and non-pageable strings

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace PasswordsC {
    [CCode (cname = "struct aes128_ctx", cheader_filename = "nettle/aes.h", has_type_id = false, destroy_function = "")]
    public struct Aes128Ctx {
    }
    [CCode (cname = "nettle_aes128_set_decrypt_key", cheader_filename = "nettle/aes.h")]
    public void aes128_set_decrypt_key (Aes128Ctx* ctx, uint8* key);
    [CCode (cname = "(nettle_cipher_func *) nettle_aes128_decrypt", cheader_filename = "nettle/aes.h,nettle/cbc.h")]
    public void* AES128_DECRYPT;
    [CCode (cname = "nettle_cbc_decrypt", cheader_filename = "nettle/cbc.h")]
    public void cbc_decrypt (void* ctx, void* cipher, size_t block_size, uint8* iv, size_t length, uint8* dst, uint8* src);
    [CCode (cname = "nettle_pbkdf2_hmac_sha1", cheader_filename = "nettle/pbkdf2.h")]
    public void pbkdf2_hmac_sha1 (size_t key_length, uint8* key, uint iterations, size_t salt_length, uint8* salt, size_t length, uint8* dst);

    // secret_schema_new() loses the order of the attributes, so the schema is filled in directly
    [CCode (cname = "SecretSchemaAttribute", cheader_filename = "libsecret/secret.h", has_type_id = false)]
    public struct SchemaAttribute {
        public unowned string name;
        public Secret.SchemaAttributeType type;
    }
    [CCode (cname = "SecretSchema", cheader_filename = "libsecret/secret.h", has_type_id = false)]
    public struct Schema {
        public unowned string name;
        public Secret.SchemaFlags flags;
        public SchemaAttribute attributes[32];
    }

    [CCode (cname = "secret_password_lookup_sync", cheader_filename = "libsecret/secret.h")]
    public char* password_lookup_sync (Secret.Schema schema, GLib.Cancellable? cancellable, ...) throws GLib.Error;
    [CCode (cname = "secret_password_free", cheader_filename = "libsecret/secret.h")]
    public void password_free (char* password);
}
