// libpwquality: only what the password popover uses

[CCode (cheader_filename = "pwquality.h", lower_case_cprefix = "pwquality_", cprefix = "pwquality_")]
namespace PWQuality {
    [CCode (cname = "pwquality_default_settings")]
    public void* default_settings ();
    [CCode (cname = "pwquality_generate")]
    public int generate (void* settings, int entropy_bits, out string? password);
    [CCode (cname = "pwquality_strerror")]
    public unowned string strerror (char* buf, size_t len, int errcode, void* auxerror);
}
