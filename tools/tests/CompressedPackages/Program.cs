// dotnet run --project tools/tests/CompressedPackages
// Synthetic packages only. No console keys or copyrighted game content.
using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using LibHac;
using LibHac.Common;
using LibHac.Common.Keys;
using LibHac.Fs;
using LibHac.Fs.Fsa;
using LibHac.FsSystem;
using LibHac.Tools.Fs;
using LibHac.Tools.FsSystem;
using ZstdSharp;
using Path = System.IO.Path;

static void Check(bool ok, string label)
{
    if (!ok) throw new Exception(label);
}

// Both partition types contain a file table, name table and concatenated contents.
static byte[] Partition(bool hashed, params (string name, byte[] data)[] files)
{
    byte[] names = Encoding.ASCII.GetBytes(string.Concat(files.Select(f => f.name + "\0")));
    int size = 16 + files.Length * (hashed ? 64 : 24);
    Array.Resize(ref names, ((size + names.Length + 511) & ~511) - size);
    using var stream = new MemoryStream();
    using var writer = new BinaryWriter(stream);
    writer.Write(hashed ? "HFS0"u8 : "PFS0"u8);
    writer.Write(files.Length);
    writer.Write(names.Length);
    writer.Write(0);
    int nameOffset = 0;
    long offset = 0;
    foreach (var (name, data) in files)
    {
        writer.Write(offset);
        writer.Write(data.LongLength);
        writer.Write(nameOffset);
        writer.Write(hashed ? 512 : 0);
        if (hashed)
        {
            writer.Write(0L);
            writer.Write(SHA256.HashData(data.AsSpan(0, 512)));
        }
        offset += data.Length;
        nameOffset += name.Length + 1;
    }
    writer.Write(names);
    foreach (var file in files) writer.Write(file.data);
    return stream.ToArray();
}

static byte[] Cartridge(byte[] secure)
{
    var root = Partition(true, ("secure", secure));
    var header = new byte[0xf000];
    "HEAD"u8.CopyTo(header.AsSpan(0x100));
    BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(0x130), header.Length);
    BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(0x138), 512);
    SHA256.HashData(root.AsSpan(0, 512)).CopyTo(header, 0x140);
    return [.. header, .. root];
}

const int block = 1 << 14;
byte[] body = new byte[(1 << 20) + block + 512];
new Random(1).NextBytes(body.AsSpan(block, block));
byte[] expected = [.. new byte[0x4000], .. body];
// Independent .NET CTR vector across the importer's 1 MiB transfer boundary.
// Section starts halfway through a block and is preceded by a plain section.
const int prefix = block / 2;
byte[] key = Enumerable.Range(1, 16).Select(i => (byte)i).ToArray();
byte[] counter = Enumerable.Range(17, 16).Select(i => (byte)i).ToArray();
using (var aes = Aes.Create())
{
    aes.Key = key;
    byte[] counters = new byte[body.Length - prefix];
    for (int i = 0; i < counters.Length; i += 16)
    {
        counter.AsSpan(0, 8).CopyTo(counters.AsSpan(i));
        BinaryPrimitives.WriteInt64BigEndian(counters.AsSpan(i + 8), (0x4000 + prefix + i) / 16);
    }
    byte[] mask = aes.EncryptEcb(counters, PaddingMode.None);
    for (int i = 0; i < mask.Length; i++) expected[0x4000 + prefix + i] ^= mask[i];
}
string entry = Convert.ToHexString(SHA256.HashData(expected)[..16]).ToLowerInvariant() + ".ncz";

byte[] NczFile(bool blocks)
{
    using var stream = new MemoryStream();
    using var writer = new BinaryWriter(stream);
    writer.Write(expected.AsSpan(0, 0x4000));
    writer.Write("NCZSECTN"u8);
    writer.Write(2L);
    writer.Write(0x4000L);
    writer.Write((long)prefix);
    writer.Write(1L); // plain section
    writer.Write(new byte[40]);
    writer.Write(0x4000L + prefix);
    writer.Write(body.LongLength - prefix);
    writer.Write(3L);
    writer.Write(0L);
    writer.Write(key);
    writer.Write(counter);
    using var compressor = new Compressor();
    if (!blocks) writer.Write(compressor.Wrap(body).ToArray());
    else
    {
        // Compressed block, raw block, short compressed final block.
        var pieces = body.Chunk(block).Select((bytes, i) =>
            i == 1 ? bytes : compressor.Wrap(bytes).ToArray()).ToArray();
        writer.Write("NCZBLOCK"u8);
        writer.Write(new byte[] { 2, 1, 0, 14 });
        writer.Write(pieces.Length);
        writer.Write(body.LongLength);
        foreach (var piece in pieces) writer.Write(piece.Length);
        foreach (var piece in pieces) writer.Write(piece);
    }
    return stream.ToArray();
}

foreach (bool blocks in new[] { false, true })
foreach (bool cartridge in new[] { false, true })
{
    byte[] partition = Partition(cartridge, (entry, NczFile(blocks)), ("meta.cnmt.nca", new byte[512]),
                                ("other.tik", new byte[512]));
    using var source = new MemoryStorage(cartridge ? Cartridge(partition) : partition);
    using var fs = GamePackage.Open(KeySet.CreateDefaultKeySet(), source, out bool isXci);
    Check(isXci == cartridge, "wrong package type");
    var paths = GamePackage.Contents(fs).Order().ToArray();
    Check(paths.SequenceEqual(new[] { "/" + entry, "/meta.cnmt.nca" }), "mixed package contents");
    using var file = new UniqueRef<IFile>();
    fs.OpenFile(ref file.Ref, paths[0].ToU8Span(), OpenMode.Read).ThrowIfFailure();
    using var input = file.Get.AsStream();
    using var output = new MemoryStream();
    Ncz.Unpack(input, output, entry);
    Check(output.ToArray().SequenceEqual(expected), "wrong restored bytes");
    Console.WriteLine($"{(isXci ? "XCZ" : "NSZ")} {(blocks ? "blocks" : "solid")} passed");
}

void Reject(byte[] data, string label)
{
    try { Ncz.Unpack(new MemoryStream(data), new MemoryStream(), entry); }
    catch (Exception ex) when (ex is InvalidDataException or EndOfStreamException or ZstdException) { return; }
    throw new Exception($"accepted {label}");
}

Reject(NczFile(false)[..0x4011], "truncated section table");
Reject(NczFile(false)[..^2], "truncated solid stream");
Reject(NczFile(true)[..^2], "truncated final block");
var corrupt = NczFile(true);
corrupt[0x4090 + 11] = 63;
Reject(corrupt, "invalid block exponent");
corrupt = NczFile(false);
corrupt[13] ^= 1;
Reject(corrupt, "incorrect content hash");
Console.WriteLine("Malformed input checks passed");

// Invoke the real entry point with a corrupted NCZ. Check the importer reports
// the failure, releases the source and removes its intermediate file.
var temp = Directory.CreateTempSubdirectory("ceus-ncz-");
try
{
    var keys = Path.Combine(temp.FullName, "prod.keys");
    var stage = Path.Combine(temp.FullName, "stage");
    var package = Path.Combine(temp.FullName, "bad.xcz");
    File.WriteAllText(keys, $"header_key = {new string('1', 64)}\n");
    byte[] original = Cartridge(Partition(true, (entry, corrupt)));
    File.WriteAllBytes(package, original);
    var log = new StringWriter();
    var stdout = Console.Out;
    try
    {
        Console.SetOut(log);
        object result = typeof(Ncz).Assembly.EntryPoint.Invoke(null, [new[] { keys, stage, package }]);
        Check((int)result == 1 && log.ToString().Contains("damaged or incomplete"), log.ToString());
    }
    finally { Console.SetOut(stdout); }
    Check(!Directory.EnumerateFileSystemEntries(stage).Any(), "staging leak");
    Check(File.ReadAllBytes(package).SequenceEqual(original), "modified input");
}
finally { temp.Delete(recursive: true); }
Console.WriteLine("Importer failure and cleanup passed");
