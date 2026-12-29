using System.Buffers.Binary;
using System.Security.Cryptography;
using ZstdSharp;

// The nsz format keeps the NCA header intact. Restore the body in bounded
// chunks, using the same section and block rules as Zonith's tools/ncz.py.
public static class Ncz
{
    const int Header = 0x4000;
    const long MaxSize = 64L << 30;
    record Section(long Start, long End, ulong Crypto, byte[] Key, byte[] Counter);

    static void Check(bool ok, string message)
    {
        if (!ok) throw new InvalidDataException(message);
    }

    public static void Unpack(Stream input, Stream output, string name) => Unpack(input, output, name, null);

    public static void Unpack(Stream input, Stream output, string name, Action<long,long>? progress)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        using var reader = new BinaryReader(input, System.Text.Encoding.UTF8, leaveOpen: true);
        var buffer = new byte[1 << 20];
        input.ReadExactly(buffer, 0, Header);
        output.Write(buffer, 0, Header);
        hash.AppendData(buffer, 0, Header);
        Check(reader.ReadBytes(8).AsSpan().SequenceEqual("NCZSECTN"u8), "Missing NCZ section table");
        long count = reader.ReadInt64();
        Check(count is > 0 and <= 65536, "Invalid NCZ section count");
        var sections = new Section[count];
        for (int i = 0; i < count; ++i)
        {
            long start = reader.ReadInt64(), size = reader.ReadInt64();
            ulong crypto = reader.ReadUInt64();
            reader.ReadUInt64(); // reserved
            Check(start >= Header && size > 0 && start <= MaxSize - size, "Invalid NCZ section size");
            if (crypto is 3 or 4) Check(start % 16 == 0, "Unaligned NCZ section");
            sections[i] = new(start, start + size, crypto, reader.ReadBytes(16), reader.ReadBytes(16));
        }
        Array.Sort(sections, (a,b) => a.Start.CompareTo(b.Start));
        for (int i = 1; i < sections.Length; ++i)
            Check(sections[i].Start >= sections[i-1].End, "Overlapping NCZ sections");
        long total = sections[^1].End, at = Header;
        int section = 0;
        void Copy(Stream plain, long length)
        {
            long end = at + length;
            while (at < end)
            {
                while (at >= sections[section].End) ++section;
                var s = sections[section];
                bool gap = at < s.Start;
                int n = (int)Math.Min(buffer.Length, Math.Min(end, gap ? s.Start : s.End) - at);
                var chunk = buffer.AsSpan(0, n);
                plain.ReadExactly(chunk);
                if (!gap && s.Crypto is 3 or 4)
                {
                    BinaryPrimitives.WriteInt64BigEndian(s.Counter.AsSpan(8), at >> 4);
                    LibHac.Crypto.Aes.EncryptCtr128(chunk, chunk, s.Key, s.Counter);
                }
                hash.AppendData(chunk);
                output.Write(chunk);
                at += n;
                progress?.Invoke(at, total);
            }
        }

        void Inflate(Stream source, long length)
        {
            using var zstd = new DecompressionStream(source);
            zstd.SetParameter(ZstdSharp.Unsafe.ZSTD_dParameter.ZSTD_d_windowLogMax, 27);
            Copy(zstd, length);
            Check(zstd.ReadByte() == -1, "Excess decompressed NCZ data");
        }

        long body = total - Header;
        if (reader.ReadBytes(8).AsSpan().SequenceEqual("NCZBLOCK"u8))
        {
            Check(reader.ReadByte() == 2 && reader.ReadByte() == 1, "Unsupported NCZ block format");
            reader.ReadByte(); // reserved
            int power = reader.ReadByte();
            Check(power is >= 14 and <= 32, "Invalid NCZ block size");
            long blockSize = 1L << power;
            uint blocks = reader.ReadUInt32();
            Check(blocks == (body + blockSize - 1) / blockSize && reader.ReadInt64() == body,
                  "NCZ block table does not match the sections");
            var sizes = new uint[blocks];
            for (int i = 0; i < sizes.Length; ++i) sizes[i] = reader.ReadUInt32();
            foreach (uint stored in sizes)
            {
                long plain = Math.Min(blockSize, total - at);
                Check(stored > 0 && stored <= input.Length - input.Position, "Invalid or truncated NCZ block");
                if (stored >= plain)
                {
                    Copy(input, plain);
                    input.Position += stored - plain; // raw last block can be padded
                }
                else
                {
                    using var slice = new Block(input, stored);
                    Inflate(slice, plain);
                }
            }
        }
        else
        {
            input.Position = Header + 16 + 64 * count;
            Inflate(input, body);
        }
        Check(input.Position == input.Length, "Trailing NCZ data");
        string id = Path.GetFileNameWithoutExtension(name);
        if (id.Length == 32)
            Check(Convert.ToHexString(hash.GetHashAndReset(), 0, 16).Equals(id, StringComparison.OrdinalIgnoreCase),
                  "NCZ content hash mismatch");
    }

    // Zstd can read ahead across frames, but must never consume the next block.
    sealed class Block(Stream source, long remaining) : Stream
    {
        public override int Read(byte[] buffer, int offset, int count)
        {
            int n = source.Read(buffer, offset, (int)Math.Min(remaining, count));
            remaining -= n;
            return n;
        }
        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
        public override void Flush() { }
    }
}
